# ==================================================================================================
# Scheduled IMAP Mail Archiving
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

  pad2 = n: (if n < 10 then "0" else "") + toString n;

  accountSubmodule = lib.types.submodule {
    options = {
      host = lib.mkOption {
        type = lib.types.str;
        description = "IMAP server hostname";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = 993;
        description = "IMAP TLS port";
      };

      user = lib.mkOption {
        type = lib.types.str;
        description = "IMAP account username";
      };

      passwordSecret = lib.mkOption {
        type = lib.types.str;
        description = "SOPS secret name containing the account password";
      };
    };
  };

  folderSubmodule = lib.types.submodule {
    options = {
      from = lib.mkOption {
        type = lib.types.str;
        description = "Source IMAP folder name";
      };

      to = lib.mkOption {
        type = lib.types.str;
        description = "Target IMAP folder name";
      };

      recursive = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Include subfolders under the source folder (assumes `/` as the IMAP hierarchy separator)";
      };
    };
  };

  jobSubmodule = lib.types.submodule {
    options = {
      source = lib.mkOption {
        type = accountSubmodule;
        description = "Source IMAP account";
      };

      target = lib.mkOption {
        type = accountSubmodule;
        description = "Target IMAP account";
      };

      minAgeDays = lib.mkOption {
        type = lib.types.ints.positive;
        default = 365;
        description = "Minimum message age in days before archiving";
      };

      deleteSource = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Delete archived messages from the source account";
      };

      maxMessagesPerSecond = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = null;
        description = "Optional rate limit in messages per second";
      };

      folders = lib.mkOption {
        type = lib.types.listOf folderSubmodule;
        description = "Folder mappings to archive";
      };

      extraArgs = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Additional command-line arguments passed to imapsync";
      };
    };
  };

  sameAccountOverlap =
    folder: folder.from == folder.to || (folder.recursive && lib.hasPrefix "${folder.from}/" folder.to);

  hasChainedMapping =
    folders:
    let
      n = builtins.length folders;
    in
    n > 1
    && lib.any (
      i:
      let
        earlier = builtins.elemAt folders i;
        laterFolders = lib.drop (i + 1) folders;
      in
      lib.any (
        later: earlier.to == later.from || (later.recursive && lib.hasPrefix "${later.from}/" earlier.to)
      ) laterFolders
    ) (lib.range 0 (n - 2));

  jobAssertions =
    name: job:
    let
      isSameAccount = job.source.host == job.target.host && job.source.user == job.target.user;
    in
    [
      {
        assertion = job.folders != [ ];
        message = "hakula.mailArchive.jobs.${name}.folders must not be empty.";
      }

      {
        assertion = !(isSameAccount && lib.any sameAccountOverlap job.folders);
        message = "hakula.mailArchive.jobs.${name} must not map a folder to itself or a descendant on the same account.";
      }

      {
        assertion = !(hasChainedMapping job.folders);
        message = "hakula.mailArchive.jobs.${name}.folders must not map a target that matches a later folder's source.";
      }
    ];

  secretNames = lib.unique (
    lib.concatMap (job: [
      job.source.passwordSecret
      job.target.passwordSecret
    ]) (builtins.attrValues cfg.jobs)
  );

  resolveAccount = account: {
    inherit (account)
      host
      port
      user
      ;
    passwordFile = secretPath account.passwordSecret;
  };

  jobsConfig = lib.mapAttrs (_: job: {
    source = resolveAccount job.source;
    target = resolveAccount job.target;
    inherit (job)
      minAgeDays
      deleteSource
      maxMessagesPerSecond
      folders
      extraArgs
      ;
  }) cfg.jobs;

  mailArchiveCmd = repoLib.mkNuCommand {
    inherit pkgs;
    name = "mail-archive";
    script = ./archive.nu;
    runtimeInputs = [ cfg.package ];
    config = {
      jobs = jobsConfig;
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.mailArchive = {
    enable = lib.mkEnableOption "scheduled IMAP mail archiving via imapsync";

    package = lib.mkPackageOption pkgs "imapsync" { };

    schedule = lib.mkOption {
      type = lib.types.submodule {
        options = {
          enable = lib.mkOption {
            type = lib.types.bool;
            default = true;
            description = "Whether to register the daily background timer";
          };

          hour = lib.mkOption {
            type = lib.types.ints.between 0 23;
            default = 4;
            description = "Hour of day (0-23) for the daily archive run";
          };

          minute = lib.mkOption {
            type = lib.types.ints.between 0 59;
            default = 0;
            description = "Minute of hour (0-59) for the daily archive run";
          };
        };
      };

      default = { };
      description = "Daily calendar schedule for mail archiving";
    };

    jobs = lib.mkOption {
      type = lib.types.attrsOf jobSubmodule;
      default = { };
      description = "Named IMAP archive jobs";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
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

      (lib.mkIf (cfg.schedule.enable && isDarwin) {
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
                Hour = cfg.schedule.hour;
                Minute = cfg.schedule.minute;
              }
            ];
            ProcessType = "Background";
            Umask = 63;
            StandardOutPath = logPath;
            StandardErrorPath = logPath;
          };
        };
      })

      (lib.mkIf (cfg.schedule.enable && !isDarwin) {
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
            OnCalendar = "*-*-* ${pad2 cfg.schedule.hour}:${pad2 cfg.schedule.minute}:00";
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
