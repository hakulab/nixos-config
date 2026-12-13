# ==================================================================================================
# Cloudreve Backup Target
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
  backupCloudreveCfg = config.hakula.services.backup.cloudreve;
  cloudreveCfg = config.hakula.services.cloudreve;

  serviceName = "cloudreve";
  dbName = serviceName;
  redisName = serviceName;
  redisServiceName = "redis-${redisName}";
  redisUser = config.services.redis.servers.${serviceName}.user;
  redisGroup = config.services.redis.servers.${serviceName}.group;
  redisSocket = "/run/${redisServiceName}/redis.sock";
  redisStateDir = "/var/lib/${redisServiceName}";

  stateDir = "/var/lib/backups/cloudreve";

  postgresConfig = {
    inherit dbName stateDir;
    dbOwner = serviceName;
    redis = {
      socket = redisSocket;
      stateDir = redisStateDir;
      user = redisUser;
      group = redisGroup;
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.cloudreve = {
    enable = lib.mkEnableOption "Cloudreve backup (PostgreSQL, Redis)";

    schedule = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "*-*-* 04:00:00";
      description = "Override the default schedule for Cloudreve backup";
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
  config = lib.mkIf (backupCfg.enable && backupCloudreveCfg.enable) {
    assertions = [
      {
        assertion = cloudreveCfg.enable;
        message = "Cloudreve backup requires Cloudreve. Enable it via hakula.services.cloudreve.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Backup target configuration
    # ----------------------------------------------------------------------------------------------
    hakula.services.backup.targets.cloudreve = {
      enable = true;

      inherit (backupCloudreveCfg) schedule;

      extraBackupArgs = [
        "--tag"
        "postgresql"
        "--tag"
        "redis"
      ];

      extraGroups = [
        redisGroup
      ];

      heartbeatUrlSecret = "cloudreve/backup-heartbeat-url";

      prepareCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-prepare-cloudreve";
        script = ../scripts/prepare-postgres.nu;
        runtimeInputs = [
          pkgs.gnutar
          pkgs.gzip
          pkgs.redis
          pkgs.util-linux
          config.services.postgresql.package
        ];
        config = postgresConfig;
      };

      restoreCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-restore-cloudreve";
        script = ../scripts/restore-postgres.nu;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gnutar
          pkgs.gzip
          pkgs.util-linux
          config.services.postgresql.package
        ];
        config = postgresConfig;
      };

      inherit (backupCloudreveCfg) restoreSnapshot;
    };
  };
}
