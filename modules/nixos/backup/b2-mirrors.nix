# ==================================================================================================
# B2 to Google Drive Encrypted Mirror
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.backup;
  serviceName = "backup";
  flock = lib.getExe' pkgs.util-linux "flock";

  enabledMirrors = lib.filterAttrs (_: m: m.enable) cfg.b2Mirrors;
  heartbeatMirrors = lib.filterAttrs (_: m: m.heartbeatUrlSecret != null) enabledMirrors;

  mirrorServiceFor = name: "backup-b2-mirror-${name}";

  rcloneConfigFile =
    if cfg.gdrive.rcloneConfigFile != null then
      cfg.gdrive.rcloneConfigFile
    else
      config.sops.templates."backup-rclone.conf".path;

  mirrorModule = lib.types.submodule (
    { name, ... }:
    {
      options = {
        enable = lib.mkEnableOption "B2 to Google Drive encrypted mirror";

        bucket = lib.mkOption {
          type = lib.types.str;
          description = "Source Backblaze B2 bucket name";
        };

        sourcePrefix = lib.mkOption {
          type = lib.types.str;
          default = "";
          description = "Optional prefix within the B2 bucket (empty mirrors the whole bucket)";
        };

        destPath = lib.mkOption {
          type = lib.types.str;
          default = "hakula-backup/b2/${name}";
          description = "Encrypted destination path on the Google Drive remote";
        };

        schedule = lib.mkOption {
          type = lib.types.str;
          default = "*-*-* 04:30:00";
          description = "Systemd calendar schedule for this mirror";
        };

        b2AccessKeyIdSecret = lib.mkOption {
          type = lib.types.str;
          description = "SOPS catalog name for the Backblaze B2 access key ID";
        };

        b2SecretAccessKeySecret = lib.mkOption {
          type = lib.types.str;
          description = "SOPS catalog name for the Backblaze B2 secret access key";
        };

        cryptPasswordSecret = lib.mkOption {
          type = lib.types.str;
          description = "SOPS catalog name for the rclone crypt password";
        };

        cryptSaltSecret = lib.mkOption {
          type = lib.types.str;
          description = "SOPS catalog name for the rclone crypt salt";
        };

        heartbeatUrlSecret = lib.mkOption {
          type = with lib.types; nullOr str;
          default = null;
          description = "SOPS catalog name for a Better Stack heartbeat URL";
        };

        transfers = lib.mkOption {
          type = lib.types.int;
          default = 2;
          description = "Number of concurrent rclone file transfers";
        };

        checkers = lib.mkOption {
          type = lib.types.int;
          default = 4;
          description = "Number of concurrent rclone checkers";
        };

        bufferSize = lib.mkOption {
          type = lib.types.str;
          default = "16M";
          description = "In-memory buffer size per transfer";
        };

        maxTransfer = lib.mkOption {
          type = lib.types.str;
          default = "700G";
          description = "Maximum data transferred per run before a soft cutoff";
        };

        memoryHigh = lib.mkOption {
          type = lib.types.str;
          default = "384M";
          description = "Systemd MemoryHigh throttle limit for the mirror unit";
        };

        memoryMax = lib.mkOption {
          type = lib.types.str;
          default = "512M";
          description = "Systemd MemoryMax hard limit for the mirror unit";
        };
      };
    }
  );

  heartbeats = lib.mapAttrs (
    name: _:
    repoLib.backup.mkHeartbeatServices {
      inherit pkgs;
      prefix = "backup-b2-mirror-heartbeat-${name}";
      label = "B2 mirror for ${name}";
      urlFile = config.sops.secrets."backup-b2-mirror-heartbeat-${name}".path;
    }
  ) heartbeatMirrors;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.b2Mirrors = lib.mkOption {
    type = lib.types.attrsOf mirrorModule;
    default = { };
    description = "Encrypted Backblaze B2 to Google Drive mirror jobs";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (cfg.enable && enabledMirrors != { }) {
    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets =
      lib.concatMapAttrs (name: mirrorCfg: {
        "backup-b2-mirror-${name}-key-id" = repoLib.secrets.mkSecret {
          name = mirrorCfg.b2AccessKeyIdSecret;
        };

        "backup-b2-mirror-${name}-app-key" = repoLib.secrets.mkSecret {
          name = mirrorCfg.b2SecretAccessKeySecret;
        };

        "backup-b2-mirror-${name}-crypt-password" = repoLib.secrets.mkSecret {
          name = mirrorCfg.cryptPasswordSecret;
        };

        "backup-b2-mirror-${name}-crypt-salt" = repoLib.secrets.mkSecret {
          name = mirrorCfg.cryptSaltSecret;
        };
      }) enabledMirrors
      // lib.mapAttrs' (
        name: mirrorCfg:
        lib.nameValuePair "backup-b2-mirror-heartbeat-${name}" (
          repoLib.secrets.mkSecret {
            name = mirrorCfg.heartbeatUrlSecret;
          }
        )
      ) heartbeatMirrors;

    # ----------------------------------------------------------------------------------------------
    # Systemd services
    # ----------------------------------------------------------------------------------------------
    systemd.services = lib.mkMerge [
      (lib.mapAttrs' (
        name: mirrorCfg:
        let
          unitName = mirrorServiceFor name;
          runtimeDir = "/run/${unitName}";

          mirrorCmd = repoLib.mkNuCommand {
            inherit pkgs;
            name = unitName;
            script = ./scripts/b2-mirror.nu;
            runtimeInputs = [
              pkgs.coreutils
              pkgs.rclone
            ];
            config = {
              inherit (mirrorCfg)
                bucket
                sourcePrefix
                destPath
                transfers
                checkers
                bufferSize
                maxTransfer
                ;
              gdriveRemote = cfg.gdrive.remote;
            };
          };
        in
        lib.nameValuePair unitName {
          description = "Mirror B2 bucket ${mirrorCfg.bucket} to encrypted Google Drive remote";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          unitConfig = heartbeats.${name}.unitConfig or { };

          serviceConfig = repoLib.systemd.hardening // {
            Type = "oneshot";
            User = serviceName;
            Group = serviceName;
            UMask = "0077";
            PrivateDevices = true;
            RuntimeDirectory = unitName;
            RuntimeDirectoryMode = "0700";
            Nice = 10;
            IOSchedulingClass = "idle";
            MemoryHigh = mirrorCfg.memoryHigh;
            MemoryMax = mirrorCfg.memoryMax;
            TimeoutStartSec = "12h";
            LoadCredential = [
              "rclone.conf:${rcloneConfigFile}"
              "b2-key-id:${config.sops.secrets."backup-b2-mirror-${name}-key-id".path}"
              "b2-app-key:${config.sops.secrets."backup-b2-mirror-${name}-app-key".path}"
              "crypt-password:${config.sops.secrets."backup-b2-mirror-${name}-crypt-password".path}"
              "crypt-salt:${config.sops.secrets."backup-b2-mirror-${name}-crypt-salt".path}"
            ];
            ExecStart = "${flock} -n ${runtimeDir}/lock ${lib.getExe mirrorCmd}";
          };
        }
      ) enabledMirrors)

      (lib.concatMapAttrs (_: heartbeat: heartbeat.services) heartbeats)
    ];

    # ----------------------------------------------------------------------------------------------
    # Systemd timers
    # ----------------------------------------------------------------------------------------------
    systemd.timers = lib.mapAttrs' (
      name: mirrorCfg:
      lib.nameValuePair (mirrorServiceFor name) {
        description = "Schedule B2 encrypted mirror for ${name}";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = mirrorCfg.schedule;
          Persistent = true;
          RandomizedDelaySec = "15m";
        };
      }
    ) enabledMirrors;
  };
}
