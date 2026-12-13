# ==================================================================================================
# Umami Backup Target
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
  backupUmamiCfg = config.hakula.services.backup.umami;
  umamiCfg = config.hakula.services.umami;

  serviceName = "umami";
  dbName = serviceName;

  stateDir = "/var/lib/backups/umami";

  postgresConfig = {
    inherit dbName stateDir;
    dbOwner = serviceName;
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.umami = {
    enable = lib.mkEnableOption "Umami backup (PostgreSQL)";

    schedule = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "*-*-* 04:00:00";
      description = "Override the default schedule for Umami backup";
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
  config = lib.mkIf (backupCfg.enable && backupUmamiCfg.enable) {
    assertions = [
      {
        assertion = umamiCfg.enable;
        message = "Umami backup requires Umami. Enable it via hakula.services.umami.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Backup target configuration
    # ----------------------------------------------------------------------------------------------
    hakula.services.backup.targets.umami = {
      enable = true;

      inherit (backupUmamiCfg) schedule;

      extraBackupArgs = [
        "--tag"
        "postgresql"
      ];

      heartbeatUrlSecret = "umami/backup-heartbeat-url";

      prepareCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-prepare-umami";
        script = ../scripts/prepare-postgres.nu;
        runtimeInputs = [
          pkgs.util-linux
          config.services.postgresql.package
        ];
        config = postgresConfig;
      };

      restoreCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-restore-umami";
        script = ../scripts/restore-postgres.nu;
        runtimeInputs = [
          pkgs.util-linux
          config.services.postgresql.package
        ];
        config = postgresConfig;
      };

      inherit (backupUmamiCfg) restoreSnapshot;
    };
  };
}
