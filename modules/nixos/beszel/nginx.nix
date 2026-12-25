# ==================================================================================================
# Beszel - Nginx Virtual Host
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  tailscale,
  ...
}:

let
  cfg = config.hakula.services.beszel;
  upstream = "http://127.0.0.1:${toString cfg.hub.port}";
in
{
  config = lib.mkIf (cfg.hub.enable && config.hakula.services.nginx.enable) {
    services.nginx.virtualHosts.${cfg.hub.domain} = repoLib.nginx.mkVhost {
      inherit config;
      extraConfig = repoLib.nginx.mkTailscaleAllow tailscale;

      locations."/" = repoLib.nginx.mkWebsocketLocation upstream;
    };
  };
}
