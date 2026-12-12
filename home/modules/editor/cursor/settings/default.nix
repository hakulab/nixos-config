# ==================================================================================================
# Cursor Settings
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  inputs,
  repoLib,
  flakeConfigName,
  isDarwin,
}:

let
  cfg = config.hakula.cursor;
  flakePath = config.hakula.nix.configPath;
  json = pkgs.formats.json { };

  # ------------------------------------------------------------------------------------------------
  # Base settings
  # ------------------------------------------------------------------------------------------------
  baseSettings = lib.importJSON ./settings.json;

  # ------------------------------------------------------------------------------------------------
  # Terminal profiles
  # ------------------------------------------------------------------------------------------------
  terminalProfiles = {
    bash = {
      args = [ "-l" ];
      icon = "terminal-bash";
      path = "bash";
    };
    tmux = {
      args = [
        "-lc"
        repoLib.tmux.editorShell
      ];
      icon = "terminal-tmux";
      path = "sh";
    };
    zsh = {
      args = [
        "-l"
        "-i"
      ];
      path = "zsh";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Portable settings
  # ------------------------------------------------------------------------------------------------
  portableSettings = {
    "bashIde.shellcheckPath" = "shellcheck";
    "bashIde.shfmt.path" = "shfmt";
    "nix.serverPath" = "nixd";
    "nix.serverSettings".nixd.formatting.command = [ "nixfmt" ];
    "nushellLanguageServer.nushellExecutablePath" = "nu";
    "terminal.integrated.profiles.linux" = terminalProfiles;
    "terminal.integrated.profiles.osx" = terminalProfiles;
  };

  # ------------------------------------------------------------------------------------------------
  # Nix settings
  # ------------------------------------------------------------------------------------------------
  nixSettings = {
    "markdownlint.configFile" = "${inputs.devkit}/.markdownlint-cli2.jsonc";
    "python.defaultInterpreterPath" = "${config.home.profileDirectory}/bin/python";
  };

  # ------------------------------------------------------------------------------------------------
  # nixd completions
  # ------------------------------------------------------------------------------------------------
  nixdCompletions =
    if flakePath != null && flakeConfigName != null then
      let
        configAttr = if isDarwin then "darwinConfigurations" else "nixosConfigurations";

        flake = ''builtins.getFlake "${flakePath}"'';
        flakeConfig = "(${flake}).${configAttr}.${builtins.toJSON flakeConfigName}";

        hmOptionsExpr = "${flakeConfig}.options.home-manager.users.type.getSubOptions []";
      in
      {
        nixpkgs.expr = "import (${flake}).inputs.nixpkgs { }";
        options = {
          home-manager.expr = hmOptionsExpr;
        }
        // (
          if isDarwin then
            { darwin.expr = "${flakeConfig}.options"; }
          else
            { nixos.expr = "${flakeConfig}.options"; }
        );
      }
    else
      { };

  # ------------------------------------------------------------------------------------------------
  # Machine settings
  # ------------------------------------------------------------------------------------------------
  # Remote windows read the local User file, so set the remote host's tool paths here.
  machineSettings = {
    "bashIde.shellcheckPath" = lib.getExe pkgs.shellcheck;
    "bashIde.shfmt.path" = lib.getExe pkgs.shfmt;
    "direnv.path.executable" = lib.getExe pkgs.direnv;
    "nix.serverPath" = lib.getExe pkgs.nixd;
    "nix.serverSettings".nixd = {
      formatting.command = [ (lib.getExe pkgs.nixfmt) ];
    }
    // nixdCompletions;
    "nushellLanguageServer.nushellExecutablePath" = lib.getExe pkgs.nushell;
  };

  # ------------------------------------------------------------------------------------------------
  # Mirrored networking settings
  # ------------------------------------------------------------------------------------------------
  # Mirrored networking already exposes WSL listeners on Windows localhost, so a forward is
  # redundant, and one that binds while the WSL server is down holds the port it needs.
  mirroredNetworkingSettings = lib.optionalAttrs cfg.mirroredNetworking.enable {
    "remote.autoForwardPorts" = false;
    "remote.forwardOnOpen" = false;
    "remote.restoreForwardedPorts" = false;
  };

  # ------------------------------------------------------------------------------------------------
  # Windows display settings
  # ------------------------------------------------------------------------------------------------
  windowsDisplaySettings = lib.importJSON ./windows-settings.json;

  # ------------------------------------------------------------------------------------------------
  # Final settings
  # ------------------------------------------------------------------------------------------------
  settingsJson = json.generate "cursor-settings.json" (
    baseSettings // portableSettings // nixSettings
  );
  machineSettingsJson = json.generate "cursor-machine-settings.json" (
    portableSettings // nixSettings // machineSettings // mirroredNetworkingSettings
  );
  windowsSettingsJson = json.generate "cursor-windows-settings.json" (
    baseSettings // portableSettings // windowsDisplaySettings
  );
in
{
  inherit
    settingsJson
    machineSettingsJson
    windowsSettingsJson
    ;
}
