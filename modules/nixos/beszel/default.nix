# ==================================================================================================
# Beszel (Monitoring)
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.beszel;

  hubUrlLocal = "http://127.0.0.1:${toString cfg.hub.port}";
in
{
  imports = [
    ./nginx.nix
  ];

  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.beszel = {
    hub = {
      enable = lib.mkEnableOption "Beszel monitoring hub";

      domain = lib.mkOption {
        type = lib.types.str;
        default = "beszel.hakula.xyz";
        description = "Hostname for the Beszel hub";
      };

      port = lib.mkOption {
        type = lib.types.port;
        default = 8090;
        description = "Localhost port for the Beszel hub";
      };
    };

    agent = {
      enable = lib.mkEnableOption "Beszel monitoring agent";

      hubUrl = lib.mkOption {
        type = lib.types.str;
        default = "https://beszel.hakula.xyz";
        description = "Beszel hub URL for remote agents";
      };
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (cfg.hub.enable || cfg.agent.enable) (
    lib.mkMerge [
      # --------------------------------------------------------------------------------------------
      # Hub
      # --------------------------------------------------------------------------------------------
      (lib.mkIf cfg.hub.enable {
        assertions = [
          {
            assertion = config.hakula.services.nginx.enable;
            message = "Beszel hub requires Nginx. Enable it via hakula.services.nginx.enable = true.";
          }
          {
            assertion = config.hakula.services.tailscale.enable;
            message = "Beszel hub requires Tailscale. Enable it via hakula.services.tailscale.enable = true.";
          }
        ];

        # ------------------------------------------------------------------------------------------
        # Secrets
        # ------------------------------------------------------------------------------------------
        sops.secrets.beszel-heartbeat-url = repoLib.secrets.mkSecret {
          name = "beszel/heartbeat-url";
        };

        sops.templates."beszel-hub.env" = {
          restartUnits = [ "beszel-hub.service" ];
          content = ''
            HEARTBEAT_URL=${config.sops.placeholder.beszel-heartbeat-url}
          '';
        };

        # ------------------------------------------------------------------------------------------
        # Beszel hub service
        # ------------------------------------------------------------------------------------------
        services.beszel.hub = {
          enable = true;
          host = "127.0.0.1";
          port = cfg.hub.port;
          environment = {
            APP_URL = "https://${cfg.hub.domain}";
            DISABLE_SSH = "true";
          };
        };

        # ------------------------------------------------------------------------------------------
        # Systemd service
        # ------------------------------------------------------------------------------------------
        systemd.services.beszel-hub = lib.mkMerge [
          repoLib.systemd.restartUnit

          {
            after = lib.optionals (config.hakula.services.backup.beszel.restoreSnapshot or null != null) [
              "backup-restore-beszel.service"
            ];
            wants = lib.optionals (config.hakula.services.backup.beszel.restoreSnapshot or null != null) [
              "backup-restore-beszel.service"
            ];
            serviceConfig.EnvironmentFile = [
              config.sops.templates."beszel-hub.env".path
            ];
          }
        ];
      })

      # --------------------------------------------------------------------------------------------
      # Agent
      # --------------------------------------------------------------------------------------------
      (lib.mkIf cfg.agent.enable {
        assertions = [
          {
            assertion = cfg.hub.enable || config.hakula.services.tailscale.enable;
            message = "Beszel agent requires Tailscale when the hub is remote. Enable it via hakula.services.tailscale.enable = true.";
          }
        ];

        # ------------------------------------------------------------------------------------------
        # Secrets
        # ------------------------------------------------------------------------------------------
        sops.secrets.beszel-hub-key = repoLib.secrets.mkSecret {
          name = "beszel/hub-key";
          restartUnits = [ "beszel-agent.service" ];
        };

        sops.secrets.beszel-agent-token = repoLib.secrets.mkSecret {
          name = "beszel/agent-token";
          restartUnits = [ "beszel-agent.service" ];
        };

        # ------------------------------------------------------------------------------------------
        # Beszel agent service
        # ------------------------------------------------------------------------------------------
        services.beszel.agent = {
          enable = true;
          openFirewall = false;
          smartmon.enable = false;
          environment = {
            DISABLE_SSH = "true";
            SKIP_GPU = true;
            SKIP_SYSTEMD = false;
            SKIP_SYSTEMD_LOGS = false;
            HUB_URL = if cfg.hub.enable then hubUrlLocal else cfg.agent.hubUrl;
            KEY_FILE = "%d/key";
            TOKEN_FILE = "%d/token";
            SYSTEM_NAME = config.networking.hostName;
          };
        };

        # ------------------------------------------------------------------------------------------
        # Systemd service
        # ------------------------------------------------------------------------------------------
        systemd.services.beszel-agent = lib.mkMerge [
          repoLib.systemd.restartUnit

          {
            after =
              lib.optionals cfg.hub.enable [ "beszel-hub.service" ]
              ++ lib.optionals (!cfg.hub.enable) [ "tailscaled.service" ];

            serviceConfig.LoadCredential = [
              "key:${config.sops.secrets.beszel-hub-key.path}"
              "token:${config.sops.secrets.beszel-agent-token.path}"
            ];
          }
        ];
      })
    ]
  );
}
