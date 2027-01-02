# ==================================================================================================
# Healthchecks (Heartbeat Monitor)
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  esc = lib.escapeShellArg;

  cfg = config.hakula.services.healthchecks;
  hcCfg = config.services.healthchecks;

  hasRestore =
    config.hakula.services.backup.enable
    && config.hakula.services.backup.healthchecks.enable
    && config.hakula.services.backup.healthchecks.restoreSnapshot != null;

  restoreOrder = lib.mkIf hasRestore {
    after = [ "backup-restore-healthchecks.service" ];
    requires = [ "backup-restore-healthchecks.service" ];
  };

  heartbeat = repoLib.heartbeat.mkHttpHeartbeat {
    inherit pkgs;
    name = "healthchecks-heartbeat";
    label = "Healthchecks";
    healthUrl = "http://127.0.0.1:${toString cfg.port}/api/v3/status/";
    urlFile = config.sops.secrets.healthchecks-heartbeat-url.path;
    afterUnits = [ "healthchecks.service" ];
  };

  manageEnv = {
    PYTHONPATH = hcCfg.package.pythonPath;
    STATIC_ROOT = "${hcCfg.dataDir}/static";
  }
  // lib.filterAttrs (_: v: v != null) hcCfg.settings;

  healthchecksManageInner = pkgs.writeShellScript "healthchecks-manage-inner" ''
    set -euo pipefail

    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (name: value: "export ${name}=${esc (toString value)}") manageEnv
    )}
    ${lib.optionalString (hcCfg.settingsFile != null) ''
      set -a
      source ${esc hcCfg.settingsFile}
      set +a
    ''}
    exec ${esc "${hcCfg.package}/opt/healthchecks/manage.py"} "$@"
  '';

  healthchecksManage = pkgs.writeShellScriptBin "healthchecks-manage" ''
    set -euo pipefail

    if [[ "$(${lib.getExe' pkgs.coreutils "id"} -un)" != ${esc hcCfg.user} ]]; then
      exec /run/wrappers/bin/sudo -u ${esc hcCfg.user} ${healthchecksManageInner} "$@"
    fi
    exec ${healthchecksManageInner} "$@"
  '';
in
{
  imports = [
    ./nginx.nix
  ];

  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.healthchecks = {
    enable = lib.mkEnableOption "Healthchecks heartbeat monitor";

    domain = lib.mkOption {
      type = lib.types.str;
      default = "health.hakula.xyz";
      readOnly = true;
      description = "Hostname for Healthchecks";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8000;
      readOnly = true;
      description = "Localhost port for Healthchecks";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.hakula.services.nginx.enable;
        message = "Healthchecks requires Nginx. Enable it via hakula.services.nginx.enable = true.";
      }
      {
        assertion = config.hakula.services.tailscale.enable;
        message = "Healthchecks requires Tailscale. Enable it via hakula.services.tailscale.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets = {
      healthchecks-secret-key = repoLib.secrets.mkSecret {
        name = "healthchecks/secret-key";
        owner = hcCfg.user;
        inherit (hcCfg) group;
        restartUnits = [
          "healthchecks.service"
          "healthchecks-sendalerts.service"
          "healthchecks-sendreports.service"
        ];
      };

      healthchecks-heartbeat-url = repoLib.secrets.mkSecret {
        name = "healthchecks/heartbeat-url";
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Healthchecks service
    # ----------------------------------------------------------------------------------------------
    services.healthchecks = {
      enable = true;
      listenAddress = "127.0.0.1";
      inherit (cfg) port;
      dataDir = "/var/lib/healthchecks";

      settings = {
        SITE_NAME = "Hakula Healthchecks";
        SITE_ROOT = "https://${cfg.domain}";
        SITE_LOGO_URL = "https://hakula.xyz/assets/images/hotlink-ok/avatar-lite.webp";
        PING_ENDPOINT = "https://${cfg.domain}/ping/";
        ALLOWED_HOSTS = [
          cfg.domain
          "127.0.0.1"
          "localhost"
        ];
        REGISTRATION_OPEN = false;
        DEBUG = false;
        APPRISE_ENABLED = "True";
        PING_BODY_LIMIT = "20000";
        SECURE_PROXY_SSL_HEADER = "HTTP_X_FORWARDED_PROTO,https";
        SECRET_KEY_FILE = config.sops.secrets.healthchecks-secret-key.path;
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Manage CLI
    # ----------------------------------------------------------------------------------------------
    # Override nixpkgs's healthchecks-manage: sudo strips PYTHONPATH across privilege
    # boundaries, so the inner script sets the environment after switching users.
    environment.systemPackages = [ (lib.hiPrio healthchecksManage) ];

    # ----------------------------------------------------------------------------------------------
    # Systemd units
    # ----------------------------------------------------------------------------------------------
    systemd.services = lib.mkMerge [
      {
        healthchecks = lib.mkMerge [
          repoLib.systemd.restartUnit
          restoreOrder
        ];
        healthchecks-sendalerts = repoLib.systemd.restartUnit;
        healthchecks-sendreports = repoLib.systemd.restartUnit;
        healthchecks-migration = restoreOrder;
      }

      heartbeat.services
    ];

    systemd.timers = heartbeat.timers;
  };
}
