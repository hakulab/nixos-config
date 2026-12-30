# ==================================================================================================
# Idle Auto-Shutdown
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.idleShutdown;

  command = repoLib.mkNuCommand {
    inherit pkgs;
    name = "idle-shutdown";
    script = ./idle-shutdown.nu;
    runtimeInputs = [
      pkgs.procps
      pkgs.systemd
    ];
    flags = {
      min-uptime-seconds = toString (cfg.minUptimeMinutes * 60);
      idle-seconds = toString (cfg.idleMinutes * 60);
      state-file = "/run/idle-shutdown/since";
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.idleShutdown = {
    enable = lib.mkEnableOption "automatic shutdown when idle";

    minUptimeMinutes = lib.mkOption {
      type = lib.types.ints.positive;
      default = 15;
      description = "Minimum uptime in minutes before idle shutdown can trigger";
    };

    idleMinutes = lib.mkOption {
      type = lib.types.ints.positive;
      default = 30;
      description = "Continuous idle duration in minutes before powering off";
    };

    checkInterval = lib.mkOption {
      type = lib.types.str;
      default = "5min";
      description = "Systemd timer interval between idle checks";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Systemd service
    # ----------------------------------------------------------------------------------------------
    systemd.services.idle-shutdown = {
      description = "Shut down the host after sustained idle time";
      serviceConfig = {
        Type = "oneshot";
        RuntimeDirectory = "idle-shutdown";
        RuntimeDirectoryPreserve = "yes";
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        ProtectKernelModules = true;
        LockPersonality = true;
        ExecStart = lib.getExe command;
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd timer
    # ----------------------------------------------------------------------------------------------
    systemd.timers.idle-shutdown = {
      description = "Periodic idle check for automatic shutdown";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "${toString cfg.minUptimeMinutes}min";
        OnUnitActiveSec = cfg.checkInterval;
        AccuracySec = "30s";
      };
    };
  };
}
