# ==================================================================================================
# Mail Backup Target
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
  mailCfg = config.hakula.services.backup.mail;

  stateDir = "/var/lib/backups/mail";

  accountModule = lib.types.submodule {
    options = {
      host = lib.mkOption {
        type = lib.types.str;
        description = "IMAP server hostname";
      };

      user = lib.mkOption {
        type = lib.types.str;
        description = "IMAP account username";
      };

      patterns = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "*" ];
        description = "IMAP mailbox patterns to pull for this account";
      };
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup.mail = {
    enable = lib.mkEnableOption "IMAP mail backup via mbsync";

    schedule = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      example = "*-*-* 06:00:00";
      description = "Override the default schedule for mail backup";
    };

    heartbeatUrlSecret = lib.mkOption {
      type = with lib.types; nullOr str;
      default = null;
      description = "SOPS catalog name for a Better Stack heartbeat URL";
    };

    accounts = lib.mkOption {
      type = lib.types.attrsOf accountModule;
      default = { };
      description = "IMAP accounts to pull into the local Maildir";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (backupCfg.enable && mailCfg.enable) {
    assertions = [
      {
        assertion = mailCfg.accounts != { };
        message = "hakula.services.backup.mail.accounts must not be empty.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets = lib.mapAttrs' (
      name: _:
      lib.nameValuePair "backup-mail-${name}-password" (
        repoLib.secrets.mkSecret {
          name = "backup/mail/${name}-password";
        }
      )
    ) mailCfg.accounts;

    # ----------------------------------------------------------------------------------------------
    # Backup target configuration
    # ----------------------------------------------------------------------------------------------
    hakula.services.backup.targets.mail = {
      enable = true;
      backend = "gdrive";
      passwordSecret = "backup/mail/restic-password";
      persistentStateDir = true;
      paths = [ "${stateDir}/maildir" ];
      inherit (mailCfg) schedule heartbeatUrlSecret;

      prepareCommand = repoLib.mkNuCommand {
        inherit pkgs;
        name = "backup-prepare-mail";
        script = ../scripts/prepare-mail.nu;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.isync
        ];
        config = {
          accounts = lib.mapAttrs (name: account: {
            inherit (account) host user patterns;
            passwordFile = config.sops.secrets."backup-mail-${name}-password".path;
          }) mailCfg.accounts;
        };
      };
    };
  };
}
