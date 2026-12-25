# ==================================================================================================
# niks3 (S3-Backed Nix Binary Cache)
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  utils,
  inputs,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.niks3;
  json = pkgs.formats.json { };

  niks3Packages = inputs.niks3.packages.${pkgs.stdenv.hostPlatform.system};
  niks3Cli = lib.getExe' niks3Packages.niks3 "niks3";
  niks3Server = lib.getExe' niks3Packages.niks3-server "niks3-server";

  hasPrivateInstance = lib.any (inst: inst.private) (lib.attrValues cfg.instances);

  hardening = repoLib.systemd.hardening // {
    PrivateDevices = true;
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
    ];
    RestrictNamespaces = true;
    RestrictRealtime = true;
    RemoveIPC = true;
    SystemCallFilter = [
      "@system-service"
      "~@privileged"
    ];
    SystemCallArchitectures = "native";
  };

  instanceSubmodule = lib.types.submodule {
    options = {
      port = lib.mkOption {
        type = lib.types.port;
        description = "Localhost port for this niks3 HTTP server";
      };

      domain = lib.mkOption {
        type = lib.types.str;
        description = "Hostname for this niks3 API server";
      };

      cacheUrl = lib.mkOption {
        type = lib.types.str;
        description = "URL where this binary cache is served";
      };

      bucket = lib.mkOption {
        type = lib.types.str;
        description = "S3 bucket name for this instance's cache objects";
      };

      private = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Restrict Nginx access for this instance to Tailscale";
      };

      githubOwners = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "GitHub owners whose public repos may push via OIDC from main and refs/tags/v*";
      };

      readProxy = {
        enable = lib.mkEnableOption "built-in read proxy for serving the cache from a private bucket";

        redirectTTL = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "15m";
          description = "TTL for presigned S3 redirects when the read proxy is enabled";
        };
      };

      priority = lib.mkOption {
        type = lib.types.int;
        # Sort after cache.nixos.org (40) so upstream packages resolve there first.
        default = 50;
        description = "Priority advertised in nix-cache-info";
      };

      gc = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = "Enable periodic garbage collection for this instance";
        };

        olderThan = lib.mkOption {
          type = lib.types.str;
          default = "720h";
          description = "Go duration before closures become eligible for garbage collection";
        };

        failedUploadsOlderThan = lib.mkOption {
          type = lib.types.str;
          default = "6h";
          description = "Go duration before failed uploads are cleaned up";
        };

        schedule = lib.mkOption {
          type = lib.types.str;
          default = "daily";
          description = "Systemd OnCalendar schedule for garbage collection";
        };

        randomizedDelaySec = lib.mkOption {
          type = lib.types.int;
          default = 1800;
          description = "Randomized delay in seconds before starting garbage collection";
        };
      };
    };
  };

  mkInstance =
    name: inst:
    let
      httpAddr = "127.0.0.1:${toString inst.port}";
      serverUrl = "https://${inst.domain}";

      apiTokenSecret = "${name}-api-token";
      r2AccessKeySecret = "${name}-r2-access-key-id";
      r2SecretKeySecret = "${name}-r2-secret-access-key";
      signingKeySecret = "${name}-signing-key";

      mkSecret =
        secretName:
        repoLib.secrets.mkSecret {
          name = secretName;
          owner = name;
          group = name;
          restartUnits = [ "${name}.service" ];
        };

      oidcConfigFile = json.generate "${name}-oidc.json" {
        providers.github = {
          issuer = "https://token.actions.githubusercontent.com";
          audience = serverUrl;
          bound_claims = {
            event_name = [
              "push"
              "schedule"
              "workflow_dispatch"
            ];
            repository_owner = inst.githubOwners;
            repository_visibility = [ "public" ];
            ref = [
              "refs/heads/main"
              "refs/tags/v*"
            ];
          };
          bound_subject = [ ];
          scopes = [ "write" ];
        };
      };

      serverArgs = [
        "--db"
        "postgres:///${name}?user=${name}"
        "--http-addr"
        httpAddr
        "--s3-endpoint"
        cfg.s3.endpoint
        "--s3-use-ssl=true"
        "--s3-bucket-lookup"
        "auto"
        "--api-token-path"
        config.sops.secrets.${apiTokenSecret}.path
        "--s3-bucket"
        inst.bucket
        "--s3-region"
        "auto"
        "--s3-access-key-path"
        config.sops.secrets.${r2AccessKeySecret}.path
        "--s3-secret-key-path"
        config.sops.secrets.${r2SecretKeySecret}.path
      ]
      ++ lib.optionals (inst.githubOwners != [ ]) [
        "--oidc-config"
        (toString oidcConfigFile)
      ]
      ++ lib.optional inst.readProxy.enable "--enable-read-proxy"
      ++ lib.optionals (inst.readProxy.enable && inst.readProxy.redirectTTL != null) [
        "--read-redirect-ttl"
        inst.readProxy.redirectTTL
      ]
      ++ [
        "--cache-url"
        inst.cacheUrl
        "--server-url"
        serverUrl
        "--cache-priority"
        (toString inst.priority)
        # R2 aborts incomplete uploads via its bucket lifecycle rule, and the scoped token only
        # grants Object Read & Write.
        "--abort-incomplete-uploads-days"
        "0"
        "--sign-key-path"
        config.sops.secrets.${signingKeySecret}.path
      ];

      gcArgs = [
        "gc"
        "--server-url"
        "http://${httpAddr}"
        "--auth-token-path"
        config.sops.secrets.${apiTokenSecret}.path
        "--older-than"
        inst.gc.olderThan
        "--failed-uploads-older-than"
        inst.gc.failedUploadsOlderThan
      ];
    in
    {
      users.${name} = {
        isSystemUser = true;
        group = name;
      };

      groups.${name} = { };

      postgresql = {
        ensureDatabases = [ name ];
        ensureUsers = [
          {
            inherit name;
            ensureDBOwnership = true;
          }
        ];

        authentication = lib.mkAfter ''
          local ${name} ${name} peer
        '';
      };

      secrets = {
        ${apiTokenSecret} = mkSecret "${name}/api-token";
        ${r2AccessKeySecret} = mkSecret "${name}/r2-access-key-id";
        ${r2SecretKeySecret} = mkSecret "${name}/r2-secret-access-key";
        ${signingKeySecret} = mkSecret "${name}/signing-key";
      };

      systemd = {
        sockets.${name} = {
          description = "${name} server socket";
          wantedBy = [ "sockets.target" ];
          socketConfig.ListenStream = httpAddr;
        };

        services = {
          ${name} = lib.mkMerge [
            repoLib.systemd.restartUnit

            {
              description = "${name} server";
              wantedBy = [ "multi-user.target" ];
              after = [
                "network.target"
                "${name}.socket"
                "postgresql.target"
              ];
              requires = [
                "${name}.socket"
                "postgresql.service"
              ];
              # Keep the socket open across restarts so clients queue in the backlog.
              stopIfChanged = false;

              serviceConfig = hardening // {
                Type = "notify";
                NotifyAccess = "main";
                WatchdogSec = "30s";
                ExecStart = "${niks3Server} ${utils.escapeSystemdExecArgs serverArgs}";
                User = name;
                Group = name;
                StateDirectory = name;
                StateDirectoryMode = "0700";
              };
            }
          ];

          "${name}-gc" = lib.mkIf inst.gc.enable {
            description = "${name} garbage collection";
            after = [
              "network.target"
              "${name}.service"
            ];
            requires = [ "${name}.service" ];

            serviceConfig = hardening // {
              Type = "oneshot";
              ExecStart = "${niks3Cli} ${utils.escapeSystemdExecArgs gcArgs}";
              User = name;
              Group = name;
            };
          };
        };

        timers."${name}-gc" = lib.mkIf inst.gc.enable {
          description = "${name} garbage collection timer";
          wantedBy = [ "timers.target" ];

          timerConfig = {
            OnCalendar = inst.gc.schedule;
            RandomizedDelaySec = inst.gc.randomizedDelaySec;
            Persistent = true;
          };
        };
      };
    };

  instanceConfigs = lib.mapAttrsToList mkInstance cfg.instances;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.niks3 = {
    enable = lib.mkEnableOption "niks3 S3-backed Nix binary cache server";

    s3.endpoint = lib.mkOption {
      type = lib.types.str;
      example = "<account-id>.r2.cloudflarestorage.com";
      description = "S3-compatible endpoint hostname shared by all niks3 instances";
    };

    instances = lib.mkOption {
      type = lib.types.attrsOf instanceSubmodule;
      default = { };
      description = "Named niks3 server instances to run on this host";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.postgresql.enable;
        message = "niks3 requires PostgreSQL. Enable it via hakula.services.postgresql.enable = true.";
      }
      {
        assertion = config.hakula.services.nginx.enable;
        message = "niks3 requires Nginx. Enable it via hakula.services.nginx.enable = true.";
      }
      {
        assertion = !hasPrivateInstance || config.hakula.services.tailscale.enable;
        message = "Private niks3 instances require Tailscale. Enable it via hakula.services.tailscale.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Users & Groups
    # ----------------------------------------------------------------------------------------------
    users = {
      users = lib.mkMerge (map (i: i.users) instanceConfigs);
      groups = lib.mkMerge (map (i: i.groups) instanceConfigs);
    };

    # ----------------------------------------------------------------------------------------------
    # PostgreSQL
    # ----------------------------------------------------------------------------------------------
    services.postgresql = {
      ensureDatabases = lib.mkMerge (map (i: i.postgresql.ensureDatabases) instanceConfigs);
      ensureUsers = lib.mkMerge (map (i: i.postgresql.ensureUsers) instanceConfigs);
      authentication = lib.mkMerge (map (i: i.postgresql.authentication) instanceConfigs);
    };

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets = lib.mkMerge (map (i: i.secrets) instanceConfigs);

    # ----------------------------------------------------------------------------------------------
    # Systemd units
    # ----------------------------------------------------------------------------------------------
    systemd = {
      sockets = lib.mkMerge (map (i: i.systemd.sockets) instanceConfigs);
      services = lib.mkMerge (map (i: i.systemd.services) instanceConfigs);
      timers = lib.mkMerge (map (i: i.systemd.timers) instanceConfigs);
    };
  };
}
