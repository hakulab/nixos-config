# ==================================================================================================
# GitHub Actions Runners
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.githubRunners;
  dataDir = "/var/lib/github-runners";
  cargoHomeRoot = "${dataDir}/cargo-home";
  cargoTargetRoot = "${dataDir}/cargo-target";
  workRoot = "${dataDir}/work";

  scriptsDir = lib.fileset.toSource {
    root = ./.;
    fileset = ./common.nu;
  };

  # ------------------------------------------------------------------------------------------------
  # Pool schema
  # ------------------------------------------------------------------------------------------------
  poolOptions = {
    options = {
      url = lib.mkOption {
        type = lib.types.str;
        description = "GitHub organization or repository URL to register runners against";
      };

      replicas = lib.mkOption {
        type = lib.types.ints.positive;
        default = 1;
        description = "Number of runner instances to run for this pool";
      };
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Runner helpers
  # ------------------------------------------------------------------------------------------------
  # services.github-runners and systemd.defaultPath already provide bash, coreutils, find, git,
  # grep, gzip, nix, sed, and tar.
  runnerPackages = [
    pkgs.bzip2
    pkgs.clang
    pkgs.curl
    pkgs.gawk
    pkgs.gh
    pkgs.glibc.bin
    pkgs.jq
    pkgs.mold
    pkgs.unzip
    pkgs.which
    pkgs.xz
    pkgs.zstd
  ];

  # actions/runner requires hook paths to end in .sh, .ps1, or .js.
  mkJobHookScript =
    phase:
    repoLib.mkNuCommand {
      inherit pkgs;
      name = "github-runners-job-${phase}.sh";
      script = ./job-hook.nu;
      runtimeInputs = [
        pkgs.coreutils
        pkgs.findutils
      ];
      libDirs = [ scriptsDir ];
      flags = {
        inherit phase;
        max-target-mb = toString (cfg.perSlotTargetGiB * 1024);
        max-disk-pct = toString cfg.perSlotDiskPct;
      };
    };

  jobStartedHookScript = mkJobHookScript "started";
  jobCompletedHookScript = mkJobHookScript "completed";

  diskGuardPackage = repoLib.mkNuCommand {
    inherit pkgs;
    name = "github-runners-disk-guard";
    script = ./disk-guard.nu;
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
      pkgs.systemd
    ];
    libDirs = [ scriptsDir ];
    flags = {
      cargo-target-root = cargoTargetRoot;
      cargo-home-root = cargoHomeRoot;
      max-target-mb = toString (cfg.maxTargetGiB * 1024);
      max-disk-pct = toString cfg.maxDiskPct;
    };
  };

  allSlots = lib.concatLists (
    lib.mapAttrsToList (
      poolName: poolCfg:
      map (
        slot:
        let
          slotName = "${poolName}-${toString slot}";
        in
        {
          inherit poolCfg slotName;
          runnerUser = "github-runner-${slotName}";
        }
      ) (lib.range 1 poolCfg.replicas)
    ) cfg.pools
  );
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.githubRunners = {
    enable = lib.mkEnableOption "GitHub Actions runners";

    tokenFile = lib.mkOption {
      type = lib.types.path;
      description = "Path to the GitHub PAT or registration token file";
    };

    extraLabels = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Additional runner labels shared across all runner pools";
    };

    pools = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule poolOptions);
      default = { };
      description = "Per-organization or per-repository runner pool configurations";
    };

    maxTargetGiB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 38;
      description = "Maximum total size in GiB across all runner Cargo target directories";
    };

    maxDiskPct = lib.mkOption {
      type = lib.types.ints.between 1 100;
      default = 80;
      description = "Root disk usage percentage threshold for pruning inactive Cargo registries";
    };

    perSlotTargetGiB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 18;
      description = "Maximum size in GiB for a single runner slot Cargo target directory";
    };

    perSlotDiskPct = lib.mkOption {
      type = lib.types.ints.between 1 100;
      default = 75;
      description = "Filesystem usage percentage threshold for per-job Cargo cache cleanup";
    };

    checkInterval = lib.mkOption {
      type = lib.types.str;
      default = "15min";
      description = "Systemd timer interval between runner disk guard checks";
    };

    memoryHigh = lib.mkOption {
      type = lib.types.str;
      default = "16G";
      description = "Systemd MemoryHigh soft limit for each runner service";
    };

    memoryMax = lib.mkOption {
      type = lib.types.str;
      default = "24G";
      description = "Systemd MemoryMax hard limit for each runner service";
    };

    cargoBuildJobs = lib.mkOption {
      type = lib.types.ints.positive;
      default = 4;
      description = "Parallel Cargo build jobs per runner slot";
    };

    rustTestThreads = lib.mkOption {
      type = lib.types.ints.positive;
      default = 4;
      description = "Parallel Rust test threads per runner slot";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Service accounts
    # ----------------------------------------------------------------------------------------------
    users = {
      groups = lib.listToAttrs (map (slot: lib.nameValuePair slot.runnerUser { }) allSlots);

      users = lib.listToAttrs (
        map (
          slot:
          lib.nameValuePair slot.runnerUser {
            isSystemUser = true;
            group = slot.runnerUser;
          }
        ) allSlots
      );
    };

    # ----------------------------------------------------------------------------------------------
    # Runner instances
    # ----------------------------------------------------------------------------------------------
    services.github-runners = lib.listToAttrs (
      map (
        slot:
        let
          slotCargoHome = "${cargoHomeRoot}/${slot.slotName}";
          slotTargetDir = "${cargoTargetRoot}/${slot.slotName}";
          slotWorkDir = "${workRoot}/${slot.slotName}";
        in
        lib.nameValuePair slot.slotName {
          enable = true;
          ephemeral = true;
          inherit (cfg) tokenFile extraLabels;
          inherit (slot.poolCfg) url;
          name = "${config.networking.hostName}-${slot.slotName}";
          replace = true;
          user = slot.runnerUser;
          group = slot.runnerUser;
          workDir = slotWorkDir;
          extraPackages = runnerPackages;
          extraEnvironment = {
            ACTIONS_RUNNER_HOOK_JOB_COMPLETED = lib.getExe jobCompletedHookScript;
            ACTIONS_RUNNER_HOOK_JOB_STARTED = lib.getExe jobStartedHookScript;
            CARGO_BUILD_JOBS = toString cfg.cargoBuildJobs;
            CARGO_HOME = slotCargoHome;
            CARGO_INCREMENTAL = "0";
            CARGO_PROFILE_DEV_DEBUG = "line-tables-only";
            CARGO_TARGET_DIR = slotTargetDir;
            CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_RUSTFLAGS = "-C link-arg=-fuse-ld=mold";
            GITHUB_RUNNER_WORK_DIR = slotWorkDir;
            RUST_TEST_THREADS = toString cfg.rustTestThreads;
          };
          serviceOverrides = {
            MemoryHigh = cfg.memoryHigh;
            MemoryMax = cfg.memoryMax;
            ReadWritePaths = [
              slotCargoHome
              slotTargetDir
              slotWorkDir
            ];
            # Ephemeral runners exit after every job, so keep a fixed 10s restart without
            # repoLib.systemd.restartUnit's RestartSteps backoff.
            Restart = lib.mkForce "always";
            RestartSec = "10s";
            # Playwright's headless Chromium zygote calls capset(2) even under --no-sandbox.
            SystemCallFilter = [ "capset" ];
          };
        }
      ) allSlots
    );

    # ----------------------------------------------------------------------------------------------
    # Systemd
    # ----------------------------------------------------------------------------------------------
    systemd = {
      services =
        lib.listToAttrs (
          map (
            slot:
            lib.nameValuePair "github-runner-${slot.slotName}" {
              unitConfig.StartLimitBurst = lib.mkForce 0;
            }
          ) allSlots
        )
        // {
          github-runners-disk-guard = {
            description = "Enforce global Cargo cache and disk bounds for GitHub Actions runners";
            serviceConfig = repoLib.systemd.hardening // {
              Type = "oneshot";
              ExecStart = lib.getExe diskGuardPackage;
              ReadWritePaths = [
                cargoHomeRoot
                cargoTargetRoot
              ];
            };
          };
        };

      timers.github-runners-disk-guard = {
        description = "Periodic disk guard for GitHub Actions runner Cargo caches";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "5min";
          OnUnitActiveSec = cfg.checkInterval;
        };
      };

      tmpfiles.rules = [
        "d ${dataDir} 0755 root root -"
        "d ${cargoHomeRoot} 0755 root root -"
        "d ${cargoTargetRoot} 0755 root root -"
        "d ${workRoot} 0755 root root -"
      ]
      ++ lib.concatMap (slot: [
        "d ${cargoHomeRoot}/${slot.slotName} 0750 ${slot.runnerUser} ${slot.runnerUser} -"
        "d ${cargoTargetRoot}/${slot.slotName} 0750 ${slot.runnerUser} ${slot.runnerUser} -"
        "d ${workRoot}/${slot.slotName} 0750 ${slot.runnerUser} ${slot.runnerUser} -"

        # Expire diagnostic logs where services.github-runners symlinks workDir/_diag.
        "e /var/log/github-runner/${slot.slotName} - - - 3d"
        "e /var/lib/github-runner/${slot.slotName}/_diag - - - 3d"
      ]) allSlots;
    };
  };
}
