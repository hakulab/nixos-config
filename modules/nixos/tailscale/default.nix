# ==================================================================================================
# Tailscale (Mesh VPN)
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.tailscale;
in
{
  imports = [
    ./nginx.nix
  ];

  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.tailscale = {
    derper = {
      enable = lib.mkEnableOption "Tailscale private DERP relay server";

      domain = lib.mkOption {
        type = lib.types.str;
        default = "derp.hakula.xyz";
        readOnly = true;
        description = "Domain name served by the private DERP relay";
      };
    };

    exitNode.enable = lib.mkEnableOption "Tailscale exit node";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      # --------------------------------------------------------------------------------------------
      # Tailscale daemon
      # --------------------------------------------------------------------------------------------
      {
        services.tailscale = {
          openFirewall = true;
          # Allow the primary user to manage `tailscale serve` (e.g. `t3 pair --tailscale`)
          # without root.
          extraSetFlags = [ "--operator=${config.hakula.user.name}" ];
        };
      }

      # --------------------------------------------------------------------------------------------
      # Private DERP relay
      # --------------------------------------------------------------------------------------------
      (lib.mkIf cfg.derper.enable {
        assertions = [
          {
            assertion = config.hakula.services.nginx.enable;
            message = "Tailscale DERP relay requires Nginx. Enable it via hakula.services.nginx.enable = true.";
          }
        ];

        # ------------------------------------------------------------------------------------------
        # DERP relay service
        # ------------------------------------------------------------------------------------------
        services.tailscale.derper = {
          enable = true;
          domain = cfg.derper.domain;
          configureNginx = false;
          openFirewall = true;
          verifyClients = true;
        };

        # ------------------------------------------------------------------------------------------
        # Systemd service
        # ------------------------------------------------------------------------------------------
        systemd.services.tailscale-derper = lib.mkMerge [
          repoLib.systemd.restartUnit

          {
            after = [
              "tailscaled.service"
            ];
            wants = [
              "tailscaled.service"
            ];
          }
        ];
      })

      # --------------------------------------------------------------------------------------------
      # Exit node
      # --------------------------------------------------------------------------------------------
      (lib.mkIf cfg.exitNode.enable {
        services.tailscale = {
          useRoutingFeatures = "server";
          extraSetFlags = [ "--advertise-exit-node" ];
        };
      })
    ]
  );
}
