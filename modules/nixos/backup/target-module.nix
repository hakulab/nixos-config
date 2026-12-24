# ==================================================================================================
# Backup Target Module
# ==================================================================================================

{
  lib,
}:

lib.types.submodule (_: {
  options = {
    enable = lib.mkEnableOption "this backup target";

    schedule = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "*-*-* 04:00:00";
      description = "Override the default schedule for this target";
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

    heartbeatUrlSecret = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "Secret catalog name for a Better Stack heartbeat URL";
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
})
