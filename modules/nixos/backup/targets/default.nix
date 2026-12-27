# ==================================================================================================
# Restic Backup Targets
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  backblaze,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.backup;
  serviceName = "backup";

  # ------------------------------------------------------------------------------------------------
  # Paths and unit names
  # ------------------------------------------------------------------------------------------------
  baseStateDir = "/var/lib/backups";
  stateDirFor = name: "${baseStateDir}/${name}";

  resticServiceFor = name: "restic-backups-${name}";
  restoreServiceFor = name: "backup-restore-${name}";
  verifyServiceFor = name: "backup-verify-${name}";

  # ------------------------------------------------------------------------------------------------
  # Target selection
  # ------------------------------------------------------------------------------------------------
  targetModule = import ./module.nix {
    inherit lib;
  };
  enabledTargets = lib.filterAttrs (_: t: t.enable) cfg.targets;
  enabledTargetList = builtins.attrValues enabledTargets;
  heartbeatTargets = lib.filterAttrs (_: t: t.heartbeatUrlSecret != null) enabledTargets;
  customPasswordTargets = lib.filterAttrs (_: t: t.passwordSecret != null) enabledTargets;
  restoreTargets = lib.filterAttrs (_: t: t.restoreSnapshot != null) enabledTargets;
  verifyTargets = lib.filterAttrs (_: t: t.verifyCommand != null) enabledTargets;
  allExtraGroups = lib.unique (lib.flatten (map (t: t.extraGroups) enabledTargetList));
  needsDefaultPassword = lib.any (t: t.passwordSecret == null) enabledTargetList;

  # ------------------------------------------------------------------------------------------------
  # Backend resolution
  # ------------------------------------------------------------------------------------------------
  repositoryFor = {
    b2 = name: "s3:https://${backblaze.s3Endpoint}/${cfg.b2Bucket}/${name}";
    gdrive = name: "rclone:gdrive:hakula-backup/restic/${name}";
  };

  resolvedTargets = lib.mapAttrs (
    name: targetCfg:
    let
      passwordAttr =
        if targetCfg.passwordSecret != null then
          "backup-restic-password-${name}"
        else
          "backup-restic-password";
    in
    {
      usesRclone = targetCfg.backend == "gdrive";
      repository = repositoryFor.${targetCfg.backend} name;
      environmentFile = config.sops.templates."backup-${targetCfg.backend}.env".path;
      passwordFile = config.sops.secrets.${passwordAttr}.path;
    }
  ) enabledTargets;

  # Above restic's 15-minute backend retry window, so only a stalled run hits it.
  resticTimeout = "1h";

  # ------------------------------------------------------------------------------------------------
  # Heartbeats
  # ------------------------------------------------------------------------------------------------
  heartbeatFor =
    name: options:
    repoLib.backup.mkHeartbeatServices (
      {
        inherit pkgs;
        prefix = "backup-heartbeat-${name}";
        urlFile = config.sops.secrets."backup-heartbeat-${name}".path;
      }
      // options
    );

  heartbeats = lib.mapAttrs (
    name: _:
    heartbeatFor name {
      label = "backup for ${name}";
    }
  ) heartbeatTargets;

  # Systemd omits MONITOR_INVOCATION_ID when units share a failure handler.
  verifyHeartbeats = lib.mapAttrs (
    name: _:
    heartbeatFor name {
      label = "backup verification for ${name}";
      servicePrefix = "backup-verify-heartbeat-${name}";
      failureOnly = true;
    }
  ) (builtins.intersectAttrs verifyTargets heartbeatTargets);
in
{
  imports = [
    ./beszel.nix
    ./cloudreve.nix
    ./mail.nix
    ./peertube.nix
    ./umami.nix
    ./vaultwarden.nix
    ./wakapi.nix
  ];

  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.backup = {
    resticPasswordSecret = lib.mkOption {
      type = lib.types.str;
      default = "backup/restic-password";
      description = "SOPS catalog name for the Restic repository password";
    };

    schedule = lib.mkOption {
      type = lib.types.str;
      default = "*-*-* 04:00:00";
      description = "Default schedule for backups";
    };

    verifySchedule = lib.mkOption {
      type = lib.types.str;
      default = "Sun *-*-* 06:00:00";
      description = "Default schedule for backup verification";
    };

    retention = {
      daily = lib.mkOption {
        type = lib.types.int;
        default = 7;
        description = "Default number of daily backups to keep";
      };

      weekly = lib.mkOption {
        type = lib.types.int;
        default = 4;
        description = "Default number of weekly backups to keep";
      };

      monthly = lib.mkOption {
        type = lib.types.int;
        default = 6;
        description = "Default number of monthly backups to keep";
      };
    };

    targets = lib.mkOption {
      type = lib.types.attrsOf targetModule;
      default = { };
      description = "Backup targets to configure";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (cfg.enable && enabledTargets != { }) {
    users.users.${serviceName}.extraGroups = allExtraGroups;

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets =
      lib.optionalAttrs needsDefaultPassword {
        backup-restic-password = repoLib.secrets.mkSecret {
          name = cfg.resticPasswordSecret;
          owner = serviceName;
          group = serviceName;
        };
      }
      // lib.mapAttrs' (
        name: targetCfg:
        lib.nameValuePair "backup-restic-password-${name}" (
          repoLib.secrets.mkSecret {
            name = targetCfg.passwordSecret;
            owner = serviceName;
            group = serviceName;
          }
        )
      ) customPasswordTargets
      // lib.mapAttrs' (
        name: targetCfg:
        lib.nameValuePair "backup-heartbeat-${name}" (
          repoLib.secrets.mkSecret {
            name = targetCfg.heartbeatUrlSecret;
          }
        )
      ) heartbeatTargets;

    # ----------------------------------------------------------------------------------------------
    # Filesystem layout (for each target)
    # ----------------------------------------------------------------------------------------------
    systemd.tmpfiles.rules = [
      "d ${baseStateDir} 0750 ${serviceName} ${serviceName} -"
    ]
    ++ lib.mapAttrsToList (
      name: _: "d ${stateDirFor name} 0700 ${serviceName} ${serviceName} -"
    ) enabledTargets;

    # ----------------------------------------------------------------------------------------------
    # Restic backups (for each target)
    # ----------------------------------------------------------------------------------------------
    services.restic.backups = lib.mapAttrs (
      name: targetCfg:
      let
        effectiveSchedule = if targetCfg.schedule != null then targetCfg.schedule else cfg.schedule;
        resolved = resolvedTargets.${name};
        stateDir = stateDirFor name;
      in
      {
        initialize = true;
        inherit (resolved) repository environmentFile passwordFile;

        paths = if targetCfg.paths != [ ] then targetCfg.paths else [ stateDir ];

        extraBackupArgs = [
          "--tag"
          name
        ]
        ++ targetCfg.extraBackupArgs;

        backupPrepareCommand = lib.optionalString (targetCfg.prepareCommand != null) (
          lib.getExe (
            repoLib.mkNuCommand {
              inherit pkgs;
              name = "backup-prepare-${name}";
              script = ../scripts/prepare.nu;
              runtimeInputs = [ pkgs.coreutils ];
              flags = {
                state-dir = stateDir;
                owner = serviceName;
                command = lib.getExe targetCfg.prepareCommand;
              }
              // lib.optionalAttrs targetCfg.persistentStateDir {
                keep-state = true;
              };
            }
          )
        );

        backupCleanupCommand = lib.optionalString (
          targetCfg.prepareCommand != null && !targetCfg.persistentStateDir
        ) "rm -rf ${lib.escapeShellArg stateDir}";

        pruneOpts = lib.cli.toCommandLineGNU { } {
          keep-daily = cfg.retention.daily;
          keep-weekly = cfg.retention.weekly;
          keep-monthly = cfg.retention.monthly;
        };

        timerConfig = {
          OnCalendar = effectiveSchedule;
          Persistent = true;
          RandomizedDelaySec = "15m";
        };
      }
    ) enabledTargets;

    # ----------------------------------------------------------------------------------------------
    # Systemd services (for each target)
    # ----------------------------------------------------------------------------------------------
    systemd.services = lib.mkMerge [
      # --------------------------------------------------------------------------------------------
      # Backup units
      # --------------------------------------------------------------------------------------------
      (lib.mapAttrs' (
        name: _:
        let
          resolved = resolvedTargets.${name};
        in
        lib.nameValuePair (resticServiceFor name) {
          path = lib.mkIf resolved.usesRclone [ pkgs.rclone ];
          serviceConfig.TimeoutStartSec = resticTimeout;
          unitConfig = heartbeats.${name}.unitConfig or { };
        }
      ) enabledTargets)

      # --------------------------------------------------------------------------------------------
      # Heartbeat services
      # --------------------------------------------------------------------------------------------
      (lib.concatMapAttrs (_: heartbeat: heartbeat.services) heartbeats)
      (lib.concatMapAttrs (_: heartbeat: heartbeat.services) verifyHeartbeats)

      # --------------------------------------------------------------------------------------------
      # Restore services
      # --------------------------------------------------------------------------------------------
      (lib.mapAttrs' (
        name: targetCfg:
        let
          resolved = resolvedTargets.${name};
          stateDir = stateDirFor name;
          restoreDir = "${stateDir}/restore";
        in
        lib.nameValuePair (restoreServiceFor name) {
          description = "Restore ${name} from Restic backup";

          after = [
            "network-online.target"
          ];
          wants = [
            "network-online.target"
          ];

          serviceConfig = {
            Type = "oneshot";
            UMask = "0077";
            EnvironmentFile = resolved.environmentFile;
            TimeoutStartSec = resticTimeout;
            ExecStart = lib.getExe (
              repoLib.mkNuCommand {
                inherit pkgs;
                name = restoreServiceFor name;
                script = ../scripts/restore.nu;
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.restic
                ]
                ++ lib.optionals resolved.usesRclone [ pkgs.rclone ];
                flags = {
                  state-dir = stateDir;
                  restore-dir = restoreDir;
                  owner = serviceName;
                  snapshot = targetCfg.restoreSnapshot;
                }
                // lib.optionalAttrs (targetCfg.restoreCommand != null) {
                  command = lib.getExe targetCfg.restoreCommand;
                };
              }
            );
          };

          environment = {
            RESTIC_REPOSITORY = resolved.repository;
            RESTIC_PASSWORD_FILE = resolved.passwordFile;
          };
        }
      ) restoreTargets)

      # --------------------------------------------------------------------------------------------
      # Verify services
      # --------------------------------------------------------------------------------------------
      (lib.mapAttrs' (
        name: targetCfg:
        let
          resolved = resolvedTargets.${name};
        in
        lib.nameValuePair (verifyServiceFor name) {
          description = "Verify ${name} Restic backup";

          after = [
            "network-online.target"
            "${resticServiceFor name}.service"
          ];
          wants = [
            "network-online.target"
          ];

          unitConfig = verifyHeartbeats.${name}.unitConfig or { };

          environment = {
            RESTIC_REPOSITORY = resolved.repository;
            RESTIC_PASSWORD_FILE = resolved.passwordFile;
          };

          serviceConfig = repoLib.systemd.hardening // {
            Type = "oneshot";
            User = serviceName;
            Group = serviceName;
            UMask = "0077";
            PrivateDevices = true;
            EnvironmentFile = resolved.environmentFile;
            TimeoutStartSec = resticTimeout;
            ExecStart = lib.getExe (
              repoLib.mkNuCommand {
                inherit pkgs;
                name = verifyServiceFor name;
                script = ../scripts/verify.nu;
                runtimeInputs = [
                  pkgs.coreutils
                  pkgs.restic
                ]
                ++ lib.optionals resolved.usesRclone [ pkgs.rclone ];
                flags = {
                  target = name;
                  path = stateDirFor name;
                  command = lib.getExe targetCfg.verifyCommand;
                };
              }
            );
          };
        }
      ) verifyTargets)
    ];

    # ----------------------------------------------------------------------------------------------
    # Systemd timers (for each verify target)
    # ----------------------------------------------------------------------------------------------
    systemd.timers = lib.mapAttrs' (
      name: _:
      lib.nameValuePair (verifyServiceFor name) {
        description = "Schedule backup verification for ${name}";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = cfg.verifySchedule;
          Persistent = true;
          RandomizedDelaySec = "15m";
        };
      }
    ) verifyTargets;
  };
}
