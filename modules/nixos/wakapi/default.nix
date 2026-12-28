# ==================================================================================================
# Wakapi (Coding Activity Tracker)
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.wakapi;
  serviceName = "wakapi";
  dbName = serviceName;
  hasRestore = config.hakula.services.backup.wakapi.restoreSnapshot or null != null;
  psql = lib.getExe' config.services.postgresql.package "psql";
in
{
  imports = [
    ./nginx.nix
  ];

  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.wakapi = {
    enable = lib.mkEnableOption "Wakapi coding activity tracker";

    domain = lib.mkOption {
      type = lib.types.str;
      default = "wakapi.hakula.xyz";
      readOnly = true;
      description = "Hostname for Wakapi";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3001;
      readOnly = true;
      description = "Localhost port for Wakapi";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.hakula.services.nginx.enable;
        message = "Wakapi requires Nginx. Enable it via hakula.services.nginx.enable = true.";
      }

      {
        assertion = config.services.postgresql.enable;
        message = "Wakapi requires PostgreSQL. Enable it via hakula.services.postgresql.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets.wakapi-cookie-key = repoLib.secrets.mkSecret {
      name = "wakapi/cookie-key";
    };

    sops.secrets.wakapi-password-salt = repoLib.secrets.mkSecret {
      name = "wakapi/password-salt";
    };

    sops.templates."wakapi.env" = {
      restartUnits = [ "wakapi.service" ];
      content = ''
        WAKAPI_COOKIE_KEY=${config.sops.placeholder.wakapi-cookie-key}
        WAKAPI_PASSWORD_SALT=${config.sops.placeholder.wakapi-password-salt}
      '';
    };

    # ----------------------------------------------------------------------------------------------
    # PostgreSQL
    # ----------------------------------------------------------------------------------------------
    services.postgresql = {
      ensureDatabases = [ dbName ];
      ensureUsers = [
        {
          name = serviceName;
          ensureDBOwnership = true;
        }
      ];

      authentication = lib.mkAfter ''
        local ${dbName} ${serviceName} peer
      '';
    };

    # ----------------------------------------------------------------------------------------------
    # Wakapi service
    # ----------------------------------------------------------------------------------------------
    services.wakapi = {
      enable = true;

      environmentFiles = [
        config.sops.templates."wakapi.env".path
      ];

      settings = {
        server = {
          listen_ipv4 = "127.0.0.1";
          listen_ipv6 = "-";
          inherit (cfg) port;
          public_url = "https://${cfg.domain}";
        };

        db = {
          dialect = "postgres";
          host = "/run/postgresql";
          port = config.services.postgresql.settings.port;
          name = dbName;
          user = serviceName;
        };

        security = {
          allow_signup = false;
          cookie_max_age = 2592000; # 30 days
          expose_metrics = false;
        };
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd services
    # ----------------------------------------------------------------------------------------------
    systemd.services.wakapi = lib.mkMerge [
      repoLib.systemd.restartUnit

      {
        after = [
          "postgresql.service"
        ]
        ++ lib.optionals hasRestore [
          "backup-restore-wakapi.service"
        ];

        requires = [
          "postgresql.service"
        ]
        ++ lib.optionals hasRestore [
          "backup-restore-wakapi.service"
        ];

        # Cap Go heap so full summary regeneration stays under earlyoom's memory / swap threshold on
        # 2 GiB servers instead of thrashing into swap.
        environment.GOMEMLIMIT = "768MiB";
      }
    ];

    # Wakapi refreshes its in-memory label cache on a 24-hour TTL, so direct SQL inserts take
    # effect without restarting the service.
    systemd.services.wakapi-auto-label = {
      description = "Auto-label Wakapi projects by repository path";
      after = [
        "postgresql.service"
        "wakapi.service"
      ];
      requires = [ "postgresql.service" ];

      serviceConfig = repoLib.systemd.hardening // {
        Type = "oneshot";
        User = serviceName;
        Group = serviceName;
        RestrictAddressFamilies = [ "AF_UNIX" ];
        ExecStart = "${psql} -v ON_ERROR_STOP=1 -d ${dbName} -f ${./auto-label.sql}";
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd timer
    # ----------------------------------------------------------------------------------------------
    systemd.timers.wakapi-auto-label = {
      description = "Daily timer for Wakapi project auto-labeling";
      wantedBy = [ "timers.target" ];

      timerConfig = {
        OnCalendar = "daily";
        Persistent = true;
        RandomizedDelaySec = "30m";
      };
    };
  };
}
