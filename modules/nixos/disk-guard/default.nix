# ==================================================================================================
# Remote-Build Disk Guard
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.diskGuard;
  homeDir = config.users.users.${config.hakula.user.name}.home;
  gib = 1024 * 1024 * 1024;

  command = repoLib.mkNuCommand {
    inherit pkgs;
    name = "disk-guard";
    script = ./disk-guard.nu;
    runtimeInputs = [
      pkgs.coreutils
      pkgs.procps
      pkgs.psmisc
      pkgs.systemd
    ];
    flags = {
      target-dir = cfg.targetDir;
      max-target-bytes = toString (cfg.maxTargetGiB * gib);
      min-free-bytes = toString (cfg.minFreeGiB * gib);
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.diskGuard = {
    enable = lib.mkEnableOption "periodic disk guard for remote-build caches and Nix store";

    targetDir = lib.mkOption {
      type = lib.types.str;
      default = "${homeDir}/.cache/remote-builds/_target";
      description = "Directory holding per-repo Cargo target subdirectories";
    };

    maxTargetGiB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 44;
      description = "Maximum total size in GiB for the shared Cargo target directory";
    };

    minFreeGiB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 25;
      description = "Minimum free space in GiB on the root filesystem before pruning";
    };

    checkInterval = lib.mkOption {
      type = lib.types.str;
      default = "15min";
      description = "Systemd timer interval between disk checks";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Systemd service
    # ----------------------------------------------------------------------------------------------
    systemd.services.disk-guard = {
      description = "Cap remote-build target cache and guard root filesystem free space";
      serviceConfig = repoLib.systemd.hardening // {
        Type = "oneshot";
        ProtectHome = "read-only";
        ReadWritePaths = [ "-${cfg.targetDir}" ];
        ExecStart = lib.getExe command;
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd timer
    # ----------------------------------------------------------------------------------------------
    systemd.timers.disk-guard = {
      description = "Periodic disk guard for remote-build caches and Nix store";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "5min";
        OnUnitActiveSec = cfg.checkInterval;
        AccuracySec = "30s";
      };
    };
  };
}
