# ==================================================================================================
# Beszel Backup Target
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
  backupBeszelCfg = config.hakula.services.backup.beszel;
  beszelHubCfg = config.hakula.services.beszel.hub;

  dataDir = "/var/lib/private/beszel-hub/beszel_data";
  stateDir = "/var/lib/backups/beszel";

  sqliteConfig = {
    inherit dataDir stateDir;
    name = "Beszel";
    primaryDb = "data.db";
    optionalDbs = [ "auxiliary.db" ];
    files = [
      {
        name = "id_ed25519";
        mode = "0600";
      }
    ];
    dirs = [ "storage" ];
    failOnMissing = false;
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.beszel = {
    enable = lib.mkEnableOption "Beszel hub backup (SQLite, key, storage)";

    schedule = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "*-*-* 04:00:00";
      description = "Override the default schedule for Beszel backup";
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
  config = lib.mkIf (backupCfg.enable && backupBeszelCfg.enable) {
    assertions = [
      {
        assertion = beszelHubCfg.enable;
        message = "Beszel backup requires Beszel hub. Enable it via hakula.services.beszel.hub.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Backup target configuration
    # ----------------------------------------------------------------------------------------------
    hakula.services.backup.targets.beszel = {
      enable = true;

      inherit (backupBeszelCfg) schedule;

      extraBackupArgs = [
        "--tag"
        "sqlite"
      ];

      heartbeatUrlSecret = "beszel/backup-heartbeat-url";

      prepareCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-prepare-beszel";
        script = ../scripts/prepare-sqlite.nu;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.sqlite
        ];
        config = sqliteConfig;
      };

      restoreCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-restore-beszel";
        script = ../scripts/restore-sqlite.nu;
        runtimeInputs = [ pkgs.coreutils ];
        config = sqliteConfig;
      };

      inherit (backupBeszelCfg) restoreSnapshot;
    };
  };
}
