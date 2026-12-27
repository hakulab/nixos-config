# ==================================================================================================
# Tailscale (Mesh VPN)
# ==================================================================================================

{
  config,
  lib,
  ...
}:

let
  cfg = config.hakula.services.tailscale;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.tailscale = {
    socksPort = lib.mkOption {
      type = lib.types.port;
      default = 1055;
      readOnly = true;
      description = "Local SOCKS5 proxy port exposed by tailscaled";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    launchd.daemons.tailscaled = {
      command = lib.mkForce (
        lib.escapeShellArgs [
          (lib.getExe' config.services.tailscale.package "tailscaled")
          "--tun=userspace-networking"
          "--socks5-server=127.0.0.1:${toString cfg.socksPort}"
        ]
      );

      serviceConfig = {
        StandardOutPath = "/var/log/tailscaled.log";
        StandardErrorPath = "/var/log/tailscaled.log";
      };
    };
  };
}
