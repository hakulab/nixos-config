# ==================================================================================================
# Umami - Nginx Virtual Host
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.umami;
  upstream = "http://127.0.0.1:${toString cfg.port}";
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    # Umami analytics
    services.nginx.virtualHosts."umami.hakula.xyz" = repoLib.nginx.mkVhost {
      inherit config;
      cloudflare = true;

      locations."/" = {
        proxyPass = upstream;
      };
    };
  };
}
