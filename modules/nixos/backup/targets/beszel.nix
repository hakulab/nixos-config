# ==================================================================================================
# Beszel Backup Target
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  ...
}:

let
  backupCfg = config.hakula.services.backup;
  backupBeszelCfg = config.hakula.services.backup.beszel;
  beszelHubCfg = config.hakula.services.beszel.hub;

  dataDir = "/var/lib/private/beszel-hub/beszel_data";
  stateDir = "/var/lib/backups/beszel";
  restoreDir = "${stateDir}/restore";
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

      paths = [ stateDir ];

      extraBackupArgs = [
        "--tag"
        "sqlite"
      ];

      runtimeInputs = [
        pkgs.sqlite
      ];

      heartbeatUrl = "https://uptime.betterstack.com/api/v1/heartbeat/3whgjNDaJMdHasKRf91TnYJP";

      prepareCommand = ''
        echo "==> Backing up Beszel SQLite databases..."

        sqlite3 "${dataDir}/data.db" ".backup '${stateDir}/data.db'"
        if [ -f "${dataDir}/auxiliary.db" ]; then
          sqlite3 "${dataDir}/auxiliary.db" ".backup '${stateDir}/auxiliary.db'"
        fi

        if [ -f "${dataDir}/id_ed25519" ]; then
          install -m0600 "${dataDir}/id_ed25519" "${stateDir}/id_ed25519"
        fi

        if [ -d "${dataDir}/storage" ]; then
          cp -a "${dataDir}/storage" "${stateDir}/storage"
        fi

        echo "==> Backup preparation complete"
      '';

      cleanupCommand = ''
        rm -rf ${stateDir}
      '';

      restoreCommand = ''
        srcDir="${restoreDir}${stateDir}"

        if [ -f "$srcDir/data.db" ]; then
          echo "==> Restoring Beszel hub data..."

          install -dm0750 "${dataDir}"
          rm -f "${dataDir}/data.db-shm" "${dataDir}/data.db-wal"
          install -m0640 "$srcDir/data.db" "${dataDir}/data.db"

          if [ -f "$srcDir/auxiliary.db" ]; then
            rm -f "${dataDir}/auxiliary.db-shm" "${dataDir}/auxiliary.db-wal"
            install -m0640 "$srcDir/auxiliary.db" "${dataDir}/auxiliary.db"
          fi

          if [ -f "$srcDir/id_ed25519" ]; then
            install -m0600 "$srcDir/id_ed25519" "${dataDir}/id_ed25519"
          fi

          if [ -d "$srcDir/storage" ]; then
            rm -rf "${dataDir}/storage"
            cp -a "$srcDir/storage" "${dataDir}/storage"
          fi
        else
          echo "data.db not found in backup, skipping Beszel restore"
        fi
      '';

      inherit (backupBeszelCfg) restoreSnapshot;
    };
  };
}
