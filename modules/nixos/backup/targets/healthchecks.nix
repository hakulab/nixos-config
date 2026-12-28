# ==================================================================================================
# Healthchecks Backup Target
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
  backupHealthchecksCfg = config.hakula.services.backup.healthchecks;
  healthchecksCfg = config.hakula.services.healthchecks;

  dataDir = "/var/lib/healthchecks";
  stateDir = "/var/lib/backups/healthchecks";

  sqliteConfig = {
    inherit dataDir stateDir;
    name = "Healthchecks";
    primaryDb = "healthchecks.sqlite";
    failOnMissing = true;
    owner = "healthchecks:healthchecks";
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.healthchecks = {
    enable = lib.mkEnableOption "Healthchecks backup (SQLite)";

    schedule = lib.mkOption {
      type = lib.types.str;
      default = backupCfg.schedule;
      example = "*-*-* 04:00:00";
      description = "Schedule for Healthchecks backup";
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
  config = lib.mkIf (backupCfg.enable && backupHealthchecksCfg.enable) {
    assertions = [
      {
        assertion = healthchecksCfg.enable;
        message = "Healthchecks backup requires Healthchecks. Enable it via hakula.services.healthchecks.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Backup target configuration
    # ----------------------------------------------------------------------------------------------
    hakula.services.backup.targets.healthchecks = {
      enable = true;

      inherit (backupHealthchecksCfg) schedule;

      extraBackupArgs = [
        "--tag"
        "sqlite"
      ];

      heartbeatSlug = "backup-healthchecks";

      prepareCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-prepare-healthchecks";
        script = ../scripts/prepare-sqlite.nu;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.sqlite
        ];
        config = sqliteConfig;
      };

      restoreCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-restore-healthchecks";
        script = ../scripts/restore-sqlite.nu;
        runtimeInputs = [ pkgs.coreutils ];
        config = sqliteConfig;
      };

      inherit (backupHealthchecksCfg) restoreSnapshot;
    };
  };
}
