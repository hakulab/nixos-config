# ==================================================================================================
# PeerTube - Nginx Virtual Hosts
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  tailscale,
  ...
}:

let
  cfg = config.hakula.services.peertube;
  upstream = "http://127.0.0.1:${toString cfg.port}";
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    services.nginx.virtualHosts = {
      # PeerTube (video streaming)
      "v.hakula.xyz" = repoLib.nginx.mkVhost {
        inherit config;
        cloudflare = true;

        locations."/" = {
          proxyPass = upstream;
          proxyWebsockets = true;
          extraConfig = ''
            ${repoLib.nginx.noBuffering}
            client_max_body_size 0;
          '';
        };
      };

      # PeerTube remote runner (Tailscale-only, bypasses Cloudflare)
      "v-direct.hakula.xyz" = repoLib.nginx.mkVhost {
        inherit config;
        # All timeouts match PeerTube's http_timeouts.request = "2 hours".
        extraConfig = ''
          client_header_timeout 7200s;
          client_body_timeout 7200s;
          send_timeout 7200s;
          proxy_send_timeout 7200s;
          proxy_read_timeout 7200s;
        ''
        + repoLib.nginx.mkTailscaleAllow tailscale;

        locations = {
          "/api/v1/runners/" = {
            proxyPass = upstream;
            extraConfig = ''
              ${repoLib.nginx.noBuffering}
              client_max_body_size 0;
            '';
          };

          "/socket.io/" = {
            proxyPass = upstream;
            proxyWebsockets = true;
          };

          "/" = {
            return = "302 https://v.hakula.xyz$request_uri";
          };
        };
      };
    };
  };
}
