# ==================================================================================================
# WakaTime Configuration
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  enableDevToolchains,
  isDesktop,
  secretPath,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  cfg = config.hakula.wakatime;
  homeDir = config.home.homeDirectory;

  wakatimeCli = lib.getExe pkgs.wakatime-cli;

  syncScript = pkgs.writeShellScript "wakatime-sync-ai-activity" ''
    set -euo pipefail
    status=0

    # --sync-offline-activity 0 syncs all queued heartbeats.
    ${wakatimeCli} --sync-offline-activity 0 || status=$?
    ${wakatimeCli} --sync-ai-activity || status=$?

    exit "$status"
  '';
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.wakatime = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = isDesktop || enableDevToolchains;
      description = "Whether to configure WakaTime / Wakapi tracking and AI activity sync";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # ------------------------------------------------------------------------------------------
        # Secrets
        # ------------------------------------------------------------------------------------------
        hakula.secrets.required."wakatime/api-key" = { };

        # ------------------------------------------------------------------------------------------
        # Configuration
        # ------------------------------------------------------------------------------------------
        home.file.".wakatime.cfg".text = ''
          [settings]
          api_url = https://wakapi.hakula.xyz/api
          api_key_vault_cmd = ${lib.getExe' pkgs.coreutils "cat"} ${secretPath "wakatime/api-key"}
          exclude_unknown_project = true
          exclude =
              ^/tmp/
              ^/private/tmp/
              ^/nix/store/
        '';

        # ------------------------------------------------------------------------------------------
        # Packages
        # ------------------------------------------------------------------------------------------
        home.packages = [
          pkgs.wakatime-cli
        ];
      }

      (lib.mkIf (!isDarwin) {
        # ------------------------------------------------------------------------------------------
        # Systemd services (Linux)
        # ------------------------------------------------------------------------------------------
        systemd.user.services = {
          wakatime-sync-ai-activity = {
            Unit = {
              Description = "Sync AI assistant activity to WakaTime";
            };

            Service = {
              Type = "exec";
              ExecStart = "${syncScript}";
            };
          };
        };

        # ------------------------------------------------------------------------------------------
        # Systemd timer (Linux)
        # ------------------------------------------------------------------------------------------
        systemd.user.timers = {
          wakatime-sync-ai-activity = {
            Unit = {
              Description = "Timer for WakaTime AI activity sync";
            };

            Timer = {
              OnCalendar = "*:0/1";
              Persistent = true;
            };

            Install = {
              WantedBy = [
                "timers.target"
              ];
            };
          };
        };
      })

      (lib.mkIf isDarwin {
        # ------------------------------------------------------------------------------------------
        # Launchd agents (macOS)
        # ------------------------------------------------------------------------------------------
        launchd.agents.wakatime-sync-ai-activity = {
          enable = true;
          config = {
            Label = "com.wakatime.sync-ai-activity";
            ProgramArguments = [ "${syncScript}" ];
            StartInterval = 60;
            StandardOutPath = "${homeDir}/Library/Logs/wakatime-sync-ai-activity.log";
            StandardErrorPath = "${homeDir}/Library/Logs/wakatime-sync-ai-activity.log";
          };
        };
      })
    ]
  );
}
