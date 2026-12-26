# ==================================================================================================
# Wakapi - Nginx Virtual Host
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.wakapi;
  upstream = "http://127.0.0.1:${toString cfg.port}";
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    services.nginx.virtualHosts.${cfg.domain} = repoLib.nginx.mkVhost {
      inherit config;
      cloudflare = true;

      locations."/" = {
        proxyPass = upstream;
      };
    };
  };
}
