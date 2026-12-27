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

  enabledMirrors = lib.filterAttrs (_: m: m.enable) cfg.b2Mirrors;
  heartbeatMirrors = lib.filterAttrs (_: m: m.heartbeatUrlSecret != null) enabledMirrors;

  mirrorServiceFor = name: "backup-b2-mirror-${name}";

  mirrorModule = lib.types.submodule {
    options = {
      enable = lib.mkEnableOption "B2 to Google Drive encrypted mirror";

      bucket = lib.mkOption {
        type = lib.types.str;
        description = "Source Backblaze B2 bucket name";
      };

      schedule = lib.mkOption {
        type = lib.types.str;
        default = "*-*-* 04:30:00";
        description = "Systemd calendar schedule for this mirror";
      };

      heartbeatUrlSecret = lib.mkOption {
        type = with lib.types; nullOr str;
        default = null;
        description = "SOPS catalog name for a Better Stack heartbeat URL";
      };
    };
  };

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
      lib.concatMapAttrs (name: _: {
        "backup-b2-mirror-${name}-key-id" = repoLib.secrets.mkSecret {
          name = "backup/b2-mirror/${name}/b2-access-key-id";
        };

        "backup-b2-mirror-${name}-app-key" = repoLib.secrets.mkSecret {
          name = "backup/b2-mirror/${name}/b2-secret-access-key";
        };

        "backup-b2-mirror-${name}-crypt-password" = repoLib.secrets.mkSecret {
          name = "backup/b2-mirror/${name}/crypt-password";
        };

        "backup-b2-mirror-${name}-crypt-salt" = repoLib.secrets.mkSecret {
          name = "backup/b2-mirror/${name}/crypt-salt";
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

          mirrorCmd = repoLib.mkNuCommand {
            inherit pkgs;
            name = unitName;
            script = ./scripts/b2-mirror.nu;
            runtimeInputs = [ pkgs.rclone ];
            config = {
              inherit (mirrorCfg) bucket;
              destPath = "hakula-backup/b2/${name}";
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
            EnvironmentFile = config.sops.templates."backup-gdrive.env".path;
            Nice = 10;
            IOSchedulingClass = "idle";
            MemoryHigh = "384M";
            MemoryMax = "512M";
            TimeoutStartSec = "12h";
            LoadCredential = [
              "b2-key-id:${config.sops.secrets."backup-b2-mirror-${name}-key-id".path}"
              "b2-app-key:${config.sops.secrets."backup-b2-mirror-${name}-app-key".path}"
              "crypt-password:${config.sops.secrets."backup-b2-mirror-${name}-crypt-password".path}"
              "crypt-salt:${config.sops.secrets."backup-b2-mirror-${name}-crypt-salt".path}"
            ];
            ExecStart = lib.getExe mirrorCmd;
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
