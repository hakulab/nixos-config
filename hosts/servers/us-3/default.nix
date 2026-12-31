# ==================================================================================================
# US-3 Host Configuration
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repo,
  repoLib,
  ...
}:

let
  inherit (config.hakula) user;
  homeDir = config.users.users.${user.name}.home;
  remoteBuildsDir = "${homeDir}/.cache/remote-builds";

  diskGuardCommand = repoLib.mkNuCommand {
    inherit pkgs;
    name = "us3-disk-guard";
    script = ./disk-guard.nu;
    runtimeInputs = [
      config.nix.package
      pkgs.coreutils
      pkgs.procps
      pkgs.psmisc
    ];
    flags = {
      target-dir = "${remoteBuildsDir}/_target";
      max-target-bytes = toString (16 * 1024 * 1024 * 1024);
      min-free-bytes = toString (25 * 1024 * 1024 * 1024);
      gc-older-than = "1d";
    };
  };
in
{
  imports = [
    repo.profiles.platform.gce
    repo.profiles.role.server
  ];

  # ------------------------------------------------------------------------------------------------
  # Deployment
  # ------------------------------------------------------------------------------------------------
  hakula.nix.extraCaches = [ "niks3-private" ];

  nix.settings = {
    min-free = lib.mkForce (20 * 1024 * 1024 * 1024);
    max-free = lib.mkForce (36 * 1024 * 1024 * 1024);
  };

  programs.nh.clean.extraArgs = lib.mkForce "--keep 2 --keep-since 1d";

  # ------------------------------------------------------------------------------------------------
  # Remote Builds
  # ------------------------------------------------------------------------------------------------
  environment.sessionVariables.SCCACHE_CACHE_SIZE = "4G";

  home-manager.users.${user.name}.hakula.cpp.ccacheSettings.max_size = "4G";

  systemd.tmpfiles.rules = [
    "d ${remoteBuildsDir} 0700 ${user.name} ${user.group} cmBM:2d"
  ];

  systemd.services.us3-disk-guard = {
    description = "Cap remote-build target cache and guard root filesystem free space";
    serviceConfig = repoLib.systemd.hardening // {
      Type = "oneshot";
      ProtectHome = "read-only";
      ReadWritePaths = [
        "-${remoteBuildsDir}"
        "/nix/var/nix"
        "/nix/store"
      ];
      ExecStart = lib.getExe diskGuardCommand;
    };
  };

  systemd.timers.us3-disk-guard = {
    description = "Periodic disk guard for remote-build caches and Nix store";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "15min";
      AccuracySec = "30s";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.idleShutdown.enable = true;

  # ------------------------------------------------------------------------------------------------
  # Containers
  # ------------------------------------------------------------------------------------------------
  virtualisation.docker = {
    enable = true;
    autoPrune.enable = true;
  };

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = "26.11";
}
