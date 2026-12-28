# ==================================================================================================
# Backup Service (Backblaze B2 / Google Drive)
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.backup;
  serviceName = "backup";

  enabledTargetList = builtins.attrValues (lib.filterAttrs (_: t: t.enable) cfg.targets);
  enabledMirrorList = builtins.attrValues (lib.filterAttrs (_: m: m.enable) cfg.b2Mirrors);
  needsB2 = lib.any (t: t.backend == "b2") enabledTargetList;
  needsGdrive = lib.any (t: t.backend == "gdrive") enabledTargetList || enabledMirrorList != [ ];
  needsHealthchecks =
    lib.any (t: t.heartbeatSlug != null) enabledTargetList
    || lib.any (m: m.heartbeatSlug != null) enabledMirrorList;
in
{
  imports = [
    ./b2-mirrors.nix
    ./targets
  ];

  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup = {
    enable = lib.mkEnableOption "Restic backup service to Backblaze B2 and Google Drive";

    b2Bucket = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "hakula-backup";
      description = "Backblaze B2 bucket name";
    };

    b2AccessKeyIdSecret = lib.mkOption {
      type = lib.types.str;
      default = "backup/b2-access-key-id";
      description = "SOPS catalog name for the Backblaze B2 access key ID";
    };

    b2SecretAccessKeySecret = lib.mkOption {
      type = lib.types.str;
      default = "backup/b2-secret-access-key";
      description = "SOPS catalog name for the Backblaze B2 secret access key";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = !needsB2 || (cfg.b2Bucket != null && cfg.b2Bucket != "");
        message = "hakula.services.backup.b2Bucket must be set when B2 backup targets are enabled.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # User & Group
    # ----------------------------------------------------------------------------------------------
    users.users.${serviceName} = {
      isSystemUser = true;
      group = serviceName;
    };

    users.groups.${serviceName} = { };

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets =
      lib.optionalAttrs needsB2 {
        backup-b2-access-key-id = repoLib.secrets.mkSecret {
          name = cfg.b2AccessKeyIdSecret;
        };

        backup-b2-secret-access-key = repoLib.secrets.mkSecret {
          name = cfg.b2SecretAccessKeySecret;
        };
      }
      // lib.optionalAttrs needsGdrive {
        backup-gdrive-client-id = repoLib.secrets.mkSecret {
          name = "backup/gdrive/client-id";
        };

        backup-gdrive-client-secret = repoLib.secrets.mkSecret {
          name = "backup/gdrive/client-secret";
        };

        backup-gdrive-token = repoLib.secrets.mkSecret {
          name = "backup/gdrive/token";
        };
      }
      // lib.optionalAttrs needsHealthchecks {
        healthchecks-ping-key = repoLib.secrets.mkSecret {
          name = "healthchecks/ping-key";
        };
      };

    sops.templates =
      lib.optionalAttrs needsB2 {
        "backup-b2.env" = {
          owner = serviceName;
          group = serviceName;
          content = ''
            AWS_ACCESS_KEY_ID=${config.sops.placeholder.backup-b2-access-key-id}
            AWS_SECRET_ACCESS_KEY=${config.sops.placeholder.backup-b2-secret-access-key}
          '';
        };
      }
      // lib.optionalAttrs needsGdrive {
        "backup-gdrive.env" = {
          owner = serviceName;
          group = serviceName;
          content = ''
            RCLONE_CONFIG=/dev/null
            RCLONE_CONFIG_GDRIVE_TYPE=drive
            RCLONE_CONFIG_GDRIVE_SCOPE=drive.file
            RCLONE_CONFIG_GDRIVE_CLIENT_ID=${config.sops.placeholder.backup-gdrive-client-id}
            RCLONE_CONFIG_GDRIVE_CLIENT_SECRET=${config.sops.placeholder.backup-gdrive-client-secret}
            RCLONE_CONFIG_GDRIVE_TOKEN='${config.sops.placeholder.backup-gdrive-token}'
          '';
        };
      };
  };
}
