# ==================================================================================================
# Restic Backup Service
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  esc = lib.escapeShellArg;

  cfg = config.hakula.services.backup;
  userName = config.hakula.user.name;
  userGroup = config.hakula.user.group;
  homeDir = config.users.users.${userName}.home;

  cacheBaseDir = "${homeDir}/Library/Caches/restic";
  logDir = "${homeDir}/Library/Logs/backups";

  enabledTargets = lib.filterAttrs (_: t: t.enable) cfg.targets;
  usesRclone = t: lib.hasPrefix "rclone:" t.repository;

  heartbeatCmd = repoLib.heartbeat.mkHeartbeatCommand {
    inherit pkgs;
    name = "backup-heartbeat";
  };

  mkRunCommand =
    name: targetCfg:
    repoLib.mkNuCommand {
      inherit pkgs;
      name = "restic-backup-${name}";
      script = ./scripts/run.nu;
      runtimeInputs = [ pkgs.restic ] ++ lib.optionals (usesRclone targetCfg) [ pkgs.rclone ];
      config = {
        inherit name;
        inherit (targetCfg)
          repository
          paths
          passwordFile
          environmentFile
          ;
        pruneOpts = repoLib.backup.defaultPruneOpts;
        cacheDir = "${cacheBaseDir}/${name}";
        commonArgs = [
          "--retry-lock"
          "5m"
        ]
        ++ lib.optionals (usesRclone targetCfg) [
          "-o"
          "rclone.timeout=5m"
        ];
        defaultEnv = lib.optionalAttrs (usesRclone targetCfg) {
          RCLONE_CONTIMEOUT = "2m";
          RCLONE_LOW_LEVEL_RETRIES = "20";
          RCLONE_RETRIES = "5";
          RCLONE_RETRIES_SLEEP = "5s";
          RCLONE_TIMEOUT = "5m";
        };
        extraBackupArgs = [
          "--tag"
          name
        ]
        ++ targetCfg.extraBackupArgs;
        heartbeat =
          if targetCfg.heartbeatUrlFile != null then
            {
              command = lib.getExe heartbeatCmd;
              urlFile = targetCfg.heartbeatUrlFile;
            }
            // lib.optionalAttrs (targetCfg.heartbeatProxy != null) {
              proxy = targetCfg.heartbeatProxy;
            }
          else
            null;
      };
    };

  targetModule = {
    options = {
      enable = lib.mkEnableOption "this backup target";

      paths = lib.mkOption {
        type = lib.types.nonEmptyListOf lib.types.str;
        description = "Paths to back up for this target";
      };

      repository = lib.mkOption {
        type = lib.types.str;
        description = "Restic repository URL";
      };

      passwordFile = lib.mkOption {
        type = lib.types.path;
        description = "Path to the file containing the Restic repository password";
      };

      environmentFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Optional KEY=VALUE environment file for storage backend credentials";
      };

      heartbeatUrlFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = "Optional path to a heartbeat URL file";
      };

      heartbeatProxy = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default =
          if config.hakula.services.tailscale.enable then
            "socks5h://127.0.0.1:${toString config.hakula.services.tailscale.socksPort}"
          else
            null;
        description = "Optional proxy URL for heartbeat requests";
      };

      extraBackupArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Extra arguments to pass to restic backup";
      };

      startCalendarInterval = lib.mkOption {
        type = lib.types.listOf (lib.types.attrsOf lib.types.int);
        default = [
          {
            Hour = 4;
            Minute = 0;
          }
        ];
        description = "Launchd StartCalendarInterval schedule for this target";
      };
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup = {
    enable = lib.mkEnableOption "Restic backup service";

    targets = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule targetModule);
      default = { };
      description = "Backup targets to configure";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (cfg.enable && enabledTargets != { }) {
    # ----------------------------------------------------------------------------------------------
    # Directory management
    # ----------------------------------------------------------------------------------------------
    system.activationScripts.preActivation.text = lib.mkAfter ''
      install -dm0750 \
        -o ${esc userName} \
        -g ${esc userGroup} \
        ${esc logDir}
    '';

    # ----------------------------------------------------------------------------------------------
    # Launchd daemons
    # ----------------------------------------------------------------------------------------------
    launchd.daemons = lib.mapAttrs' (
      name: targetCfg:
      lib.nameValuePair "restic-backup-${name}" {
        command = lib.getExe (mkRunCommand name targetCfg);

        serviceConfig = {
          UserName = userName;
          GroupName = userGroup;
          StartCalendarInterval = targetCfg.startCalendarInterval;
          ProcessType = "Background";
          LowPriorityIO = true;
          Nice = 10;
          Umask = 63; # 0077
          StandardOutPath = "${logDir}/${name}.log";
          StandardErrorPath = "${logDir}/${name}.log";

          EnvironmentVariables = {
            HOME = homeDir;
          };
        };
      }
    ) enabledTargets;
  };
}
