# ==================================================================================================
# PeerTube Backup Target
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
  backupPeertubeCfg = config.hakula.services.backup.peertube;
  peertubeCfg = config.hakula.services.peertube;

  serviceName = "peertube";
  dataDir = "/var/lib/${serviceName}";

  dbName = serviceName;

  redisName = serviceName;
  redisServiceName = "redis-${redisName}";
  redisUser = config.services.redis.servers.${redisName}.user;
  redisGroup = config.services.redis.servers.${redisName}.group;
  redisSocket = "/run/${redisServiceName}/redis.sock";
  redisStateDir = "/var/lib/${redisServiceName}";

  stateDir = "/var/lib/backups/peertube";

  postgresConfig = {
    inherit dbName stateDir;
    dbOwner = serviceName;
    redis = {
      socket = redisSocket;
      stateDir = redisStateDir;
      user = redisUser;
      group = redisGroup;
    };
    dataDir = {
      label = "PeerTube";
      path = dataDir;
      owner = "${serviceName}:${serviceName}";
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.peertube = {
    enable = lib.mkEnableOption "PeerTube backup (PostgreSQL, Redis, local storage)";

    schedule = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "*-*-* 04:00:00";
      description = "Override the default schedule for PeerTube backup";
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
  config = lib.mkIf (backupCfg.enable && backupPeertubeCfg.enable) {
    assertions = [
      {
        assertion = peertubeCfg.enable;
        message = "PeerTube backup requires PeerTube. Enable it via hakula.services.peertube.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Backup target configuration
    # ----------------------------------------------------------------------------------------------
    hakula.services.backup.targets.peertube = {
      enable = true;

      inherit (backupPeertubeCfg) schedule;

      paths = [
        stateDir
        dataDir
      ];

      extraBackupArgs = [
        "--tag"
        "postgresql"
        "--tag"
        "redis"
        # Videos already on B2 object storage
        "--exclude"
        "${dataDir}/storage/original-video-files"
        "--exclude"
        "${dataDir}/storage/web-videos"
        "--exclude"
        "${dataDir}/storage/streaming-playlists"
        # Ephemeral / regenerable data
        "--exclude"
        "${dataDir}/storage/cache"
        "--exclude"
        "${dataDir}/storage/tmp"
        "--exclude"
        "${dataDir}/storage/tmp_persistent"
        "--exclude"
        "${dataDir}/storage/logs"
        "--exclude"
        "${dataDir}/storage/bin"
        "--exclude"
        "${dataDir}/storage/redundancy"
        "--exclude"
        "${dataDir}/www"
      ];

      extraGroups = [
        serviceName
        redisGroup
      ];

      heartbeatUrlSecret = "peertube/backup-heartbeat-url";

      prepareCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-prepare-peertube";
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
        name = "backup-restore-peertube";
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

      inherit (backupPeertubeCfg) restoreSnapshot;
    };
  };
}
