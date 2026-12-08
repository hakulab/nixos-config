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

  hubPort = 8090;
  tailscaleServePort = 8443;
  hubUrlLocal = "http://127.0.0.1:${toString hubPort}";
  agentEnvFile = config.sops.templates."beszel-agent.env".path;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.beszel = {
    hub.enable = lib.mkEnableOption "Beszel monitoring hub";
    agent.enable = lib.mkEnableOption "Beszel monitoring agent";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (cfg.hub.enable || cfg.agent.enable) (
    lib.mkMerge [
      # --------------------------------------------------------------------------------------------
      # Shared secrets
      # --------------------------------------------------------------------------------------------
      {
        sops.secrets.beszel-hub-url = repoLib.secrets.mkSecret {
          name = "beszel/hub-url";
        };
      }

      # --------------------------------------------------------------------------------------------
      # Hub
      # --------------------------------------------------------------------------------------------
      (lib.mkIf cfg.hub.enable {
        assertions = [
          {
            assertion = config.hakula.services.tailscale.enable;
            message = "Beszel hub requires Tailscale. Enable it via hakula.services.tailscale.enable = true.";
          }
        ];

        # ------------------------------------------------------------------------------------------
        # Secrets
        # ------------------------------------------------------------------------------------------
        sops.templates."beszel-hub.env" = {
          restartUnits = [ "beszel-hub.service" ];
          content = "APP_URL=${config.sops.placeholder.beszel-hub-url}\n";
        };

        # ------------------------------------------------------------------------------------------
        # Beszel hub service
        # ------------------------------------------------------------------------------------------
        services.beszel.hub = {
          enable = true;
          host = "127.0.0.1";
          port = hubPort;
          environment.DISABLE_SSH = "true";
          environmentFile = config.sops.templates."beszel-hub.env".path;
        };

        # ------------------------------------------------------------------------------------------
        # Systemd services
        # ------------------------------------------------------------------------------------------
        systemd.services.beszel-hub = repoLib.systemd.restartUnit;

        systemd.services.beszel-hub-tailscale-serve = lib.mkMerge [
          repoLib.systemd.restartUnit

          {
            description = "Expose Beszel hub over Tailscale Serve";
            after = [
              "tailscaled.service"
              "beszel-hub.service"
            ];
            wants = [
              "tailscaled.service"
              "beszel-hub.service"
            ];
            partOf = [
              "beszel-hub.service"
            ];
            wantedBy = [
              "multi-user.target"
            ];

            serviceConfig = {
              Type = "simple";
              ExecStart = lib.concatStringsSep " " [
                (lib.getExe config.services.tailscale.package)
                "serve"
                "--yes"
                "--https=${toString tailscaleServePort}"
                hubUrlLocal
              ];
            };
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

        sops.templates."beszel-agent.env" = lib.mkIf (!cfg.hub.enable) {
          restartUnits = [ "beszel-agent.service" ];
          content = "HUB_URL=${config.sops.placeholder.beszel-hub-url}\n";
        };

        # ------------------------------------------------------------------------------------------
        # Beszel agent service
        # ------------------------------------------------------------------------------------------
        services.beszel.agent = {
          enable = true;
          openFirewall = false;
          smartmon.enable = false;
          environmentFile = lib.mkIf (!cfg.hub.enable) agentEnvFile;
          environment = {
            DISABLE_SSH = "true";
            SKIP_GPU = true;
            SKIP_SYSTEMD = false;
            SKIP_SYSTEMD_LOGS = false;
            KEY_FILE = "%d/key";
            TOKEN_FILE = "%d/token";
            SYSTEM_NAME = config.networking.hostName;
          }
          // lib.optionalAttrs cfg.hub.enable {
            HUB_URL = hubUrlLocal;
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
