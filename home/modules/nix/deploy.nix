# ==================================================================================================
# Nix Deployment Commands
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  flakeConfigName,
  hostType,
  isDesktop,
  servers,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  json = pkgs.formats.json { };

  # ------------------------------------------------------------------------------------------------
  # Post-switch sync
  # ------------------------------------------------------------------------------------------------
  # Re-sync side effects that depend on WSL interop. Empty on hosts without it.
  postSwitchList =
    lib.optional config.hakula.fonts.windowsSync.enable "install-windows-fonts"
    ++ lib.optional (
      config.hakula.cursor.enable && config.hakula.cursor.windowsSync.enable
    ) "sync-windows-cursor-settings"
    ++ lib.optional (
      config.hakula.zed.enable && config.hakula.zed.windowsSync.enable
    ) "sync-windows-zed-settings";

  # ------------------------------------------------------------------------------------------------
  # Deploy commands
  # ------------------------------------------------------------------------------------------------
  mkDeployCommand =
    name: deployConfig:
    repoLib.mkNuCommand {
      inherit pkgs name;
      script = ./nix-deploy.nu;
      makeWrapperArgs = [
        "--set"
        "NIX_DEPLOY_CONFIG"
        (json.generate "${name}.json" deployConfig)
      ];
    };

  nixdpCommand = mkDeployCommand "nixdp" {
    mode = "colmena";
  };

  nixswCommand = mkDeployCommand "nixsw" {
    mode = if isDarwin then "nh-darwin" else "nh-os";
    inherit flakeConfigName;
    postSwitchCommands = lib.optionals isLinux postSwitchList;
  };

  upHosts = lib.mapAttrs (_: server: {
    instance = server.name;
    zone = server.iap.zone;
    project = server.iap.project;
    ssh_host = server.displayName;
  }) (lib.filterAttrs (_: server: server ? iap) servers);

  upCommand = repoLib.mkNuCommand {
    inherit pkgs;
    name = "up";
    script = ./up.nu;
    flags = {
      hosts-file = pkgs.writeText "up-hosts.json" (builtins.toJSON upHosts);
    };
  };

  # ------------------------------------------------------------------------------------------------
  # NixOS rollback command
  # ------------------------------------------------------------------------------------------------
  # Runs in the caller's environment so post-switch commands keep a live WSL_INTEROP socket.
  nixrollCommand = pkgs.writeShellScriptBin "nixroll" (
    lib.concatStringsSep "\n" (
      [
        "set -euo pipefail"
        ''sudo nixos-rebuild switch --rollback --flake '.#${flakeConfigName}' "$@"''
      ]
      ++ postSwitchList
    )
  );
in
{
  home.packages = [
    nixdpCommand
  ]
  ++ lib.optional (flakeConfigName != null) nixswCommand
  ++ lib.optional (isDesktop && hostType == "personal") upCommand
  ++ lib.optional (isLinux && flakeConfigName != null) nixrollCommand;
}
