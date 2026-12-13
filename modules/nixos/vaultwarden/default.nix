# ==================================================================================================
# Vaultwarden (Password Manager)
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

  cfg = config.hakula.services.vaultwarden;
  hasRestore = config.hakula.services.backup.vaultwarden.restoreSnapshot or null != null;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.vaultwarden = {
    enable = lib.mkEnableOption "Vaultwarden password manager";

    domain = lib.mkOption {
      type = lib.types.str;
      default = "vault.hakula.xyz";
      description = "Hostname for Vaultwarden";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8222;
      description = "Localhost port for Vaultwarden";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.hakula.services.nginx.enable;
        message = "Vaultwarden requires Nginx. Enable it via hakula.services.nginx.enable = true.";
      }
      {
        assertion = config.hakula.services.tailscale.enable;
        message = "Vaultwarden requires Tailscale. Enable it via hakula.services.tailscale.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets.vaultwarden-heartbeat-url = repoLib.secrets.mkSecret {
      name = "vaultwarden/heartbeat-url";
      owner = "vaultwarden";
      group = "vaultwarden";
    };

    sops.secrets.vaultwarden-push-installation-id = repoLib.secrets.mkSecret {
      name = "vaultwarden/push-installation-id";
    };

    sops.secrets.vaultwarden-push-installation-key = repoLib.secrets.mkSecret {
      name = "vaultwarden/push-installation-key";
    };

    sops.templates."vaultwarden.env" = {
      restartUnits = [ "vaultwarden.service" ];
      content = ''
        PUSH_INSTALLATION_ID=${config.sops.placeholder.vaultwarden-push-installation-id}
        PUSH_INSTALLATION_KEY=${config.sops.placeholder.vaultwarden-push-installation-key}
      '';
    };

    # ----------------------------------------------------------------------------------------------
    # Vaultwarden service
    # ----------------------------------------------------------------------------------------------
    services.vaultwarden = {
      enable = true;
      dbBackend = "sqlite";
      environmentFile = config.sops.templates."vaultwarden.env".path;
      config = {
        DOMAIN = "https://${cfg.domain}";
        ROCKET_ADDRESS = "127.0.0.1";
        ROCKET_PORT = cfg.port;
        IP_HEADER = "X-Real-IP";
        EXTENDED_LOGGING = true;
        SIGNUPS_ALLOWED = false;
        INVITATIONS_ALLOWED = false;
        SHOW_PASSWORD_HINT = false;
        PUSH_ENABLED = true;
        PUSH_RELAY_URI = "https://push.bitwarden.com";
        PUSH_IDENTITY_URI = "https://identity.bitwarden.com";
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd services
    # ----------------------------------------------------------------------------------------------
    systemd.services.vaultwarden = lib.mkMerge [
      repoLib.systemd.restartUnit

      (lib.optionalAttrs hasRestore {
        after = [ "backup-restore-vaultwarden.service" ];
        wants = [ "backup-restore-vaultwarden.service" ];
      })
    ];

    systemd.services.vaultwarden-heartbeat = {
      description = "Report Vaultwarden liveness to BetterStack heartbeat";

      after = [
        "network-online.target"
        "vaultwarden.service"
      ];
      wants = [
        "network-online.target"
      ];

      serviceConfig = {
        Type = "oneshot";
        User = "vaultwarden";
        Group = "vaultwarden";
      };

      path = [
        pkgs.coreutils
        pkgs.curl
      ];

      script = ''
        set -euo pipefail

        curl "http://127.0.0.1:${toString cfg.port}/alive" \
          -fsSL \
          --connect-timeout 5 \
          --max-time 10 \
          >/dev/null

        url="$(cat ${esc config.sops.secrets.vaultwarden-heartbeat-url.path})"
        printf 'url = "%s"\n' "$url" \
          | curl \
            -fsSL \
            --connect-timeout 5 \
            --max-time 15 \
            -K - \
            >/dev/null
      '';
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd timer
    # ----------------------------------------------------------------------------------------------
    systemd.timers.vaultwarden-heartbeat = {
      description = "Timer for Vaultwarden liveness heartbeat";
      wantedBy = [
        "timers.target"
      ];

      timerConfig = {
        OnBootSec = "1min";
        OnUnitActiveSec = "60s";
        AccuracySec = "10s";
      };
    };
  };
}
