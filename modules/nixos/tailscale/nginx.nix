# ==================================================================================================
# Tailscale DERP - Nginx Virtual Host
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.tailscale;
  upstream = "http://127.0.0.1:${toString config.services.tailscale.derper.port}";
in
{
  config = lib.mkIf (cfg.enable && cfg.derper.enable && config.hakula.services.nginx.enable) {
    services.nginx.virtualHosts.${cfg.derper.domain} = repoLib.nginx.mkVhost {
      inherit config;
      http2 = false;

      locations = {
        "/derp" = repoLib.nginx.mkWebsocketLocation upstream;

        "= /bootstrap-dns" = {
          proxyPass = upstream;
        };

        "= /generate_204" = {
          proxyPass = upstream;
        };

        "/" = {
          return = "404";
        };
      };
    };
  };
}
