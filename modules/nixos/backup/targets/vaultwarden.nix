# ==================================================================================================
# Vaultwarden Backup Target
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
  backupVaultwardenCfg = config.hakula.services.backup.vaultwarden;
  vaultwardenCfg = config.hakula.services.vaultwarden;

  dataDir = "/var/lib/vaultwarden";
  stateDir = "/var/lib/backups/vaultwarden";

  sqliteConfig = {
    inherit dataDir stateDir;
    name = "Vaultwarden";
    primaryDb = "db.sqlite3";
    files = [
      {
        name = "rsa_key.pem";
        mode = "0600";
      }
      {
        name = "rsa_key.pub.pem";
        mode = "0644";
      }
      {
        name = "config.json";
        mode = "0640";
      }
    ];
    dirs = [
      "attachments"
      "sends"
    ];
    failOnMissing = true;
    owner = "vaultwarden:vaultwarden";
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.vaultwarden = {
    enable = lib.mkEnableOption "Vaultwarden backup (SQLite, keys, attachments, sends)";

    schedule = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "*-*-* 04:00:00";
      description = "Override the default schedule for Vaultwarden backup";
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
  config = lib.mkIf (backupCfg.enable && backupVaultwardenCfg.enable) {
    assertions = [
      {
        assertion = vaultwardenCfg.enable;
        message = "Vaultwarden backup requires Vaultwarden. Enable it via hakula.services.vaultwarden.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Backup target configuration
    # ----------------------------------------------------------------------------------------------
    hakula.services.backup.targets.vaultwarden = {
      enable = true;

      inherit (backupVaultwardenCfg) schedule;

      extraBackupArgs = [
        "--tag"
        "sqlite"
      ];

      heartbeatUrlSecret = "vaultwarden/backup-heartbeat-url";

      prepareCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-prepare-vaultwarden";
        script = ../scripts/prepare-sqlite.nu;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.sqlite
        ];
        config = sqliteConfig;
      };

      restoreCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-restore-vaultwarden";
        script = ../scripts/restore-sqlite.nu;
        runtimeInputs = [ pkgs.coreutils ];
        config = sqliteConfig;
      };

      inherit (backupVaultwardenCfg) restoreSnapshot;

      verifyCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-verify-vaultwarden";
        script = ../scripts/verify-vaultwarden.nu;
        runtimeInputs = [
          pkgs.openssl
          pkgs.sqlite
        ];
      };
    };
  };
}
