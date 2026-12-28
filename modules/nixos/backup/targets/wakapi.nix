# ==================================================================================================
# Wakapi Backup Target
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  backupCfg = config.hakula.services.backup;
  backupWakapiCfg = config.hakula.services.backup.wakapi;
  wakapiCfg = config.hakula.services.wakapi;

  serviceName = "wakapi";
  dbName = serviceName;

  stateDir = "/var/lib/backups/wakapi";

  postgresConfig = {
    inherit dbName stateDir;
    dbOwner = serviceName;
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.wakapi = {
    enable = lib.mkEnableOption "Wakapi backup (PostgreSQL)";

    schedule = lib.mkOption {
      type = lib.types.str;
      default = backupCfg.schedule;
      example = "*-*-* 04:00:00";
      description = "Schedule for Wakapi backup";
    };

    restoreSnapshot = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "latest";
      description = "Snapshot ID to restore from (e.g., 'latest', or a specific snapshot ID)";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (backupCfg.enable && backupWakapiCfg.enable) {
    assertions = [
      {
        assertion = wakapiCfg.enable;
        message = "Wakapi backup requires Wakapi. Enable it via hakula.services.wakapi.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Backup target configuration
    # ----------------------------------------------------------------------------------------------
    hakula.services.backup.targets.wakapi = {
      enable = true;

      inherit (backupWakapiCfg) schedule;

      extraBackupArgs = [
        "--tag"
        "postgresql"
      ];

      heartbeatSlug = "backup-wakapi";

      prepareCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-prepare-wakapi";
        script = ../scripts/prepare-postgres.nu;
        runtimeInputs = [
          pkgs.util-linux
          config.services.postgresql.package
        ];
        config = postgresConfig;
      };

      restoreCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-restore-wakapi";
        script = ../scripts/restore-postgres.nu;
        runtimeInputs = [
          pkgs.util-linux
          config.services.postgresql.package
        ];
        config = postgresConfig;
      };

      inherit (backupWakapiCfg) restoreSnapshot;
    };
  };
}
