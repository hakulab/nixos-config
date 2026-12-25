# ==================================================================================================
# Cloudreve - Nginx Virtual Host
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.cloudreve;
  upstream = "http://127.0.0.1:${toString cfg.port}";

  proxyLocation = {
    proxyPass = upstream;
  };

  unbufferedLocation = proxyLocation // {
    extraConfig = repoLib.nginx.noBuffering;
  };
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    services.nginx.virtualHosts."cloud.hakula.xyz" = repoLib.nginx.mkVhost {
      inherit config;
      cloudflare = true;
      extraConfig = repoLib.nginx.longTimeout;

      locations = {
        "/api/v4/file/archive/" = unbufferedLocation;
        "/api/v4/file/content/" = unbufferedLocation;
        "/api/v4/file/upload" = unbufferedLocation;
        "/api/" = proxyLocation;
        "/assets/" = proxyLocation;
        "/dav" = unbufferedLocation;
        "/f/" = proxyLocation;

        "= /sw.js" = {
          alias = ./cloudreve-sw-cleanup.js;
          extraConfig = repoLib.nginx.noCache + ''
            # Persistent no-op SW: clears old Workbox caches on activate and stays registered
            # without a fetch handler so Cloudreve does not re-register its Workbox SW on load.
            default_type application/javascript;
          '';
        };

        "/" = {
          proxyPass = upstream;
          extraConfig = ''
            proxy_hide_header Cache-Control;
            proxy_hide_header Pragma;
            proxy_hide_header Expires;
            add_header Cache-Control 'no-cache, must-revalidate' always;
          '';
        };
      };
    };
  };
}
