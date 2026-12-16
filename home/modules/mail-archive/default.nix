# ==================================================================================================
# Scheduled IMAP Mail Archiving
# ==================================================================================================
# Archives messages older than 365 days into a target IMAP account via imapsync.
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  secretPath,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  cfg = config.hakula.mailArchive;
  homeDir = config.home.homeDirectory;
  logPath = "${homeDir}/Library/Logs/mail-archive.log";

  # ------------------------------------------------------------------------------------------------
  # Helpers
  # ------------------------------------------------------------------------------------------------
  accountOptions = defaultTarget: {
    host =
      lib.mkOption {
        type = lib.types.str;
        description = "IMAP server hostname";
      }
      // lib.optionalAttrs defaultTarget { default = cfg.target.host; };

    user =
      lib.mkOption {
        type = lib.types.str;
        description = "IMAP account username";
      }
      // lib.optionalAttrs defaultTarget { default = cfg.target.user; };

    passwordSecret =
      lib.mkOption {
        type = lib.types.str;
        description = "SOPS secret name containing the account password";
      }
      // lib.optionalAttrs defaultTarget { default = cfg.target.passwordSecret; };
  };

  jobAssertions =
    name: job:
    let
      isSameAccount = job.host == cfg.target.host && job.user == cfg.target.user;
      sources = builtins.attrNames job.folders;
      targets = builtins.attrValues job.folders;
    in
    [
      {
        assertion = job.folders != { };
        message = "hakula.mailArchive.jobs.${name}.folders must not be empty.";
      }

      {
        assertion = !(isSameAccount && lib.any (from: job.folders.${from} == from) sources);
        message = "hakula.mailArchive.jobs.${name} must not map a folder to itself on the same account.";
      }

      {
        assertion = !(lib.any (to: builtins.elem to sources) targets);
        message = "hakula.mailArchive.jobs.${name}.folders must not map a target that matches another source.";
      }
    ];

  secretNames = lib.unique (
    [ cfg.target.passwordSecret ] ++ lib.mapAttrsToList (_: job: job.passwordSecret) cfg.jobs
  );

  resolveAccount = account: {
    inherit (account)
      host
      user
      ;
    passwordFile = secretPath account.passwordSecret;
  };

  mailArchiveCmd = repoLib.mkNuCommand {
    inherit pkgs;
    name = "mail-archive";
    script = ./archive.nu;
    runtimeInputs = [ pkgs.imapsync ];
    config = {
      target = resolveAccount cfg.target;
      jobs = lib.mapAttrs (_: job: {
        source = resolveAccount job;
        inherit (job) folders;
      }) cfg.jobs;
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.mailArchive = {
    enable = lib.mkEnableOption "scheduled IMAP mail archiving via imapsync";

    target = lib.mkOption {
      type = lib.types.submodule {
        options = accountOptions false;
      };
      description = "Destination IMAP archive account";
    };

    jobs = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options = accountOptions true // {
            folders = lib.mkOption {
              type = lib.types.attrsOf lib.types.str;
              description = "Source-to-target IMAP folder mappings";
            };
          };
        }
      );

      default = { };
      description = "Named IMAP archive jobs (source defaults to target for same-account archiving)";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # ------------------------------------------------------------------------------------------
        # Assertions
        # ------------------------------------------------------------------------------------------
        assertions = lib.concatLists (lib.mapAttrsToList jobAssertions cfg.jobs);

        # ------------------------------------------------------------------------------------------
        # Secrets
        # ------------------------------------------------------------------------------------------
        hakula.secrets.required = lib.genAttrs secretNames (_: { });

        # ------------------------------------------------------------------------------------------
        # Packages
        # ------------------------------------------------------------------------------------------
        home.packages = [
          mailArchiveCmd
        ];
      }

      (lib.mkIf isDarwin {
        # ------------------------------------------------------------------------------------------
        # Launchd agents (macOS)
        # ------------------------------------------------------------------------------------------
        launchd.agents.mail-archive = {
          enable = true;
          config = {
            Label = "com.hakula.mail-archive";
            ProgramArguments = [ (lib.getExe mailArchiveCmd) ];
            StartCalendarInterval = [
              {
                Hour = 4;
                Minute = 0;
              }
            ];
            ProcessType = "Background";
            Umask = 63;
            StandardOutPath = logPath;
            StandardErrorPath = logPath;
          };
        };
      })

      (lib.mkIf (!isDarwin) {
        # ------------------------------------------------------------------------------------------
        # Systemd services (Linux)
        # ------------------------------------------------------------------------------------------
        systemd.user.services.mail-archive = {
          Unit = {
            Description = "Archive old IMAP messages via imapsync";
          };

          Service = {
            Type = "oneshot";
            ExecStart = lib.getExe mailArchiveCmd;
          };
        };

        # ------------------------------------------------------------------------------------------
        # Systemd timers (Linux)
        # ------------------------------------------------------------------------------------------
        systemd.user.timers.mail-archive = {
          Unit = {
            Description = "Daily timer for IMAP mail archiving";
          };

          Timer = {
            OnCalendar = "*-*-* 04:00:00";
            Persistent = true;
          };

          Install = {
            WantedBy = [
              "timers.target"
            ];
          };
        };
      })
    ]
  );
}
