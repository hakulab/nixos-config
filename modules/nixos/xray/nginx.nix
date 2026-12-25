# ==================================================================================================
# Xray - Nginx Integration
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  inherit (config.hakula.network)
    internalHttpsSocket
    internalRealitySocket
    internalWsSocket
    realitySniHost
    ;

  cfg = config.hakula.services.xray;
  wsUpstream = "http://unix:${internalWsSocket}";
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    # Xray's DynamicUser must traverse the runtime directory to reach the socket.
    systemd.services.nginx.serviceConfig.RuntimeDirectoryMode = lib.mkForce "0755";

    services.nginx = {
      commonHttpConfig = lib.mkBefore ''
        set_real_ip_from unix:;
        real_ip_header proxy_protocol;
      '';

      # Route by TLS Server Name Indication (SNI):
      # - REALITY → Xray
      # - Everything else → nginx HTTPS (Unix socket)
      # `proxy_protocol` applies to every backend, so each must accept the PROXY header.
      streamConfig = ''
        map $ssl_preread_server_name $backend {
          ${realitySniHost} unix:${internalRealitySocket};
          default unix:${internalHttpsSocket};
        }

        server {
          listen 443;
          ${lib.optionalString config.networking.enableIPv6 "listen [::]:443;"}
          error_log /var/log/nginx/stream-error.log crit;
          ssl_preread on;
          preread_timeout 5s;
          proxy_protocol on;
          proxy_pass $backend;
        }
      '';

      virtualHosts = {
        # Xray REALITY fallback (serves only the configured REALITY SNI host)
        ${realitySniHost} = repoLib.nginx.mkVhost {
          inherit config;

          locations."/" = {
            proxyPass = "https://$reality_upstream";
            extraConfig = ''
              set $reality_upstream ${realitySniHost};
              proxy_ssl_server_name on;
              proxy_ssl_name ${realitySniHost};
              proxy_set_header Host ${realitySniHost};
              resolver 8.8.8.8 1.1.1.1;
            '';
          };
        };

        # Xray WebSocket proxy (with Cloudflare CDN)
        # WebSocket avoids false positives that Cloudflare's DDoS protection raises against gRPC.
        "${config.networking.hostName}-cdn.hakula.xyz" = repoLib.nginx.mkVhost {
          inherit config;
          cloudflare = true;
          http2 = false;

          locations = {
            "/ws" = {
              proxyPass = wsUpstream;
              proxyWebsockets = true;
              extraConfig = ''
                proxy_redirect off;
                proxy_connect_timeout 60s;
                proxy_send_timeout 60s;
                proxy_read_timeout 300s;
              '';
            };

            "/" = {
              return = "302 https://hakula.xyz";
            };
          };
        };
      };
    };
  };
}
