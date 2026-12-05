# ==================================================================================================
# Zed Editor Configuration
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  inputs,
  repoLib,
  ...
}:

let
  cfg = config.hakula.zed;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.zed = {
    enable = lib.mkEnableOption "Zed editor configuration";

    windowsSync = {
      enable = lib.mkEnableOption "syncing Zed settings and keymaps to Windows (WSL only)";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable (
    let
      inherit (inputs.devkit.lib.mkLib pkgs) dprint dprintConfig;

      markdownFormatter = pkgs.writeShellApplication {
        name = "devkit-format-markdown";
        text = ''
          exec ${lib.getExe dprint} fmt \
            --config ${dprintConfig} \
            --stdin md
        '';
      };

      tmuxShell = pkgs.writeShellApplication {
        name = "zed-tmux-shell";
        text = repoLib.tmux.editorShell;
      };

      pruneStaleSettings = pkgs.writeShellApplication {
        name = "zed-prune-stale-settings";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.jq
        ];
        text = ''
          settings_file="${config.xdg.configHome}/zed/settings.json"
          if [[ ! -f "$settings_file" ]]; then
            exit 0
          fi

          tmp_file=$(mktemp "${config.xdg.configHome}/zed/.settings.json.XXXXXX")
          trap 'rm -f "$tmp_file"' EXIT

          jq \
            'del(.terminal.shell.with_arguments, .languages.Markdown.formatter.external.arguments)' \
            "$settings_file" >"$tmp_file"
          mv "$tmp_file" "$settings_file"
        '';
      };

      # --------------------------------------------------------------------------------------------
      # Module imports
      # --------------------------------------------------------------------------------------------
      settings = import ./settings.nix {
        inherit pkgs lib;
        inherit (config.agents) acp;
        markdownFormatterCommand = lib.getName markdownFormatter;
        tmuxShellCommand = lib.getName tmuxShell;
      };

      windowsSync = import ./windows-sync.nix {
        inherit pkgs repoLib;
        inherit (settings) windowsSettingsJson windowsKeymapsJson;
      };
    in
    {
      # --------------------------------------------------------------------------------------------
      # Editor configuration
      # --------------------------------------------------------------------------------------------
      programs.zed-editor = {
        enable = true;
        package = null;
        installRemoteServer = false;
        mutableUserSettings = true;
        mutableUserKeymaps = true;
        inherit (settings) extensions userSettings userKeymaps;
      };

      # Home Manager's mutableUserSettings deep-merges into settings.json and never removes keys
      # that were previously managed and later dropped or restructured.
      home.activation.zedPruneStaleSettings =
        lib.hm.dag.entryBetween [ "zedSettingsActivation" ] [ "writeBoundary" ]
          ''
            run ${lib.getExe pruneStaleSettings}
          '';

      # --------------------------------------------------------------------------------------------
      # Packages
      # --------------------------------------------------------------------------------------------
      home.packages = [
        pkgs.gitlab-ci-ls
        markdownFormatter
        tmuxShell
      ]
      ++ lib.optional cfg.windowsSync.enable windowsSync.syncWindowsSettings;
    }
  );
}
