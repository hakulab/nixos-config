# ==================================================================================================
# Vaultwarden Backup Target
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  ...
}:

let
  backupCfg = config.hakula.services.backup;
  backupVaultwardenCfg = config.hakula.services.backup.vaultwarden;
  vaultwardenCfg = config.hakula.services.vaultwarden;

  dataDir = "/var/lib/vaultwarden";
  stateDir = "/var/lib/backups/vaultwarden";
  restoreDir = "${stateDir}/restore";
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

      paths = [ stateDir ];

      extraBackupArgs = [
        "--tag"
        "sqlite"
      ];

      runtimeInputs = [
        pkgs.sqlite
      ];

      heartbeatUrl = null;

      prepareCommand = ''
        echo "==> Backing up Vaultwarden data..."

        mkdir -p ${stateDir}
        if [ -f "${dataDir}/db.sqlite3" ]; then
          sqlite3 "${dataDir}/db.sqlite3" ".backup '${stateDir}/db.sqlite3'"
        fi

        if [ -f "${dataDir}/rsa_key.pem" ]; then
          install -m0600 "${dataDir}/rsa_key.pem" "${stateDir}/rsa_key.pem"
        fi

        if [ -f "${dataDir}/rsa_key.pub.pem" ]; then
          install -m0644 "${dataDir}/rsa_key.pub.pem" "${stateDir}/rsa_key.pub.pem"
        fi

        if [ -f "${dataDir}/config.json" ]; then
          install -m0640 "${dataDir}/config.json" "${stateDir}/config.json"
        fi

        if [ -d "${dataDir}/attachments" ]; then
          cp -a "${dataDir}/attachments" "${stateDir}/attachments"
        fi

        if [ -d "${dataDir}/sends" ]; then
          cp -a "${dataDir}/sends" "${stateDir}/sends"
        fi

        echo "==> Backup preparation complete"
      '';

      cleanupCommand = ''
        rm -rf ${stateDir}
      '';

      restoreCommand = ''
        srcDir="${restoreDir}${stateDir}"

        if [ -d "$srcDir" ]; then
          echo "==> Restoring Vaultwarden data..."

          install -dm0750 "${dataDir}"
          rm -f "${dataDir}/db.sqlite3-shm" "${dataDir}/db.sqlite3-wal"

          if [ -f "$srcDir/db.sqlite3" ]; then
            install -m0640 "$srcDir/db.sqlite3" "${dataDir}/db.sqlite3"
          fi

          if [ -f "$srcDir/rsa_key.pem" ]; then
            install -m0600 "$srcDir/rsa_key.pem" "${dataDir}/rsa_key.pem"
          fi

          if [ -f "$srcDir/rsa_key.pub.pem" ]; then
            install -m0644 "$srcDir/rsa_key.pub.pem" "${dataDir}/rsa_key.pub.pem"
          fi

          if [ -f "$srcDir/config.json" ]; then
            install -m0640 "$srcDir/config.json" "${dataDir}/config.json"
          fi

          if [ -d "$srcDir/attachments" ]; then
            rm -rf "${dataDir}/attachments"
            cp -a "$srcDir/attachments" "${dataDir}/attachments"
          fi

          if [ -d "$srcDir/sends" ]; then
            rm -rf "${dataDir}/sends"
            cp -a "$srcDir/sends" "${dataDir}/sends"
          fi

          chown -R vaultwarden:vaultwarden "${dataDir}"
        else
          echo "Vaultwarden backup directory not found in snapshot, skipping restore"
        fi
      '';

      inherit (backupVaultwardenCfg) restoreSnapshot;
    };
  };
}
