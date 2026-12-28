# ==================================================================================================
# Backup Target Module
# ==================================================================================================

{
  lib,
  defaultPasswordSecret,
  defaultSchedule,
}:

lib.types.submodule (
  { name, ... }:
  {
    options = {
      enable = lib.mkEnableOption "this backup target";

      schedule = lib.mkOption {
        type = lib.types.str;
        default = defaultSchedule;
        example = "*-*-* 04:00:00";
        description = "Schedule for this backup target";
      };

      backend = lib.mkOption {
        type = lib.types.enum [
          "b2"
          "gdrive"
        ];
        default = "b2";
        description = "Storage backend for this backup target";
      };

      passwordSecret = lib.mkOption {
        type = lib.types.str;
        default = defaultPasswordSecret;
        description = "SOPS catalog name for the Restic repository password";
      };

      persistentStateDir = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Preserve the target state directory across backup runs";
      };

      paths = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Paths to backup for this target";
      };

      extraBackupArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Extra arguments to pass to restic backup";
      };

      extraGroups = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Extra groups for the backup user (for accessing target resources)";
      };

      heartbeatSlug = lib.mkOption {
        type = with lib.types; nullOr str;
        default = "backup-${name}";
        description = "Healthchecks check slug for backup heartbeats";
      };

      prepareCommand = lib.mkOption {
        type = with lib.types; nullOr package;
        default = null;
        description = "Package run before backup with the state directory as its argument";
      };

      restoreCommand = lib.mkOption {
        type = with lib.types; nullOr package;
        default = null;
        description = "Package run after restore with the restore directory as its argument";
      };

      restoreSnapshot = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        example = "latest";
        description = "Snapshot ID to restore from (e.g., 'latest', or a specific snapshot ID)";
      };

      verifyCommand = lib.mkOption {
        type = with lib.types; nullOr package;
        default = null;
        description = "Package run during verification with the restored directory as its argument";
      };
    };
  }
)
