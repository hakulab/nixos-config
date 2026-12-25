# ==================================================================================================
# Nginx (Web Server)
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

  cfg = config.hakula.services.nginx;
  xrayEnabled = config.hakula.services.xray.enable;
  xrayWsUpstream = "http://unix:${internalWsSocket}";
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.nginx = {
    enable = lib.mkEnableOption "Nginx web server";

    acmeDnsTokenSecret = lib.mkOption {
      type = lib.types.str;
      default = "cloudflare/dns-api-token";
      description = "Secret catalog name for the Cloudflare DNS API token used by ACME";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Users & Groups
    # ----------------------------------------------------------------------------------------------
    users.users.acme = {
      isSystemUser = true;
      group = "acme";
    };

    users.groups.acme = { };

    users.users.nginx = {
      isSystemUser = true;
      group = "nginx";
      extraGroups = [
        "acme"
      ];
    };

    users.groups.nginx = { };

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets.cloudflare-dns-api-token = repoLib.secrets.mkSecret {
      name = cfg.acmeDnsTokenSecret;
    };

    # ----------------------------------------------------------------------------------------------
    # ACME (Let's Encrypt)
    # ----------------------------------------------------------------------------------------------
    security.acme = {
      acceptTerms = true;

      defaults = {
        email = "i@hakula.xyz";
        dnsProvider = "cloudflare";
        credentialFiles.CF_DNS_API_TOKEN_FILE = config.sops.secrets.cloudflare-dns-api-token.path;
        dnsResolver = "1.1.1.1:53";
      };

      certs."hakula.xyz" = {
        domain = "*.hakula.xyz";
        extraDomainNames = [
          "hakula.xyz"
        ];
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Nginx service
    # ----------------------------------------------------------------------------------------------
    systemd.services.nginx = lib.mkMerge [
      repoLib.systemd.restartUnit

      (lib.mkIf xrayEnabled {
        # Xray's DynamicUser must traverse the runtime directory to reach the socket.
        serviceConfig.RuntimeDirectoryMode = lib.mkForce "0755";
      })
    ];

    services.nginx = {
      enable = true;
      enableReload = true;
      user = "nginx";
      group = "nginx";
      recommendedGzipSettings = true;
      recommendedOptimisation = true;
      recommendedProxySettings = true;
      recommendedTlsSettings = true;
      clientMaxBodySize = "500M";

      appendConfig = ''
        worker_rlimit_nofile 65536;
      '';

      eventsConfig = ''
        worker_connections 4096;
        multi_accept on;
      '';

      commonHttpConfig =
        lib.optionalString xrayEnabled ''
          set_real_ip_from unix:;
          real_ip_header proxy_protocol;

        ''
        + ''
          map $host $log_host {
            _ -;
            default $host;
          }

          map $remote_addr $log_addr {
            unix: $proxy_protocol_addr;
            default $remote_addr;
          }

          log_format main escape=json '${
            builtins.toJSON {
              time = "$time_iso8601";
              host = "$log_host";
              remote_addr = "$log_addr";
              proxy_protocol_addr = "$proxy_protocol_addr";
              remote_user = "$remote_user";
              request = "$request";
              status = "$status";
              body_bytes_sent = "$body_bytes_sent";
              request_length = "$request_length";
              request_time = "$request_time";
              upstream_response_time = "$upstream_response_time";
              http_referer = "$http_referer";
              http_user_agent = "$http_user_agent";
            }
          }';
          access_log /var/log/nginx/access.log main;
        '';

      # Route by TLS Server Name Indication (SNI):
      # - REALITY → Xray
      # - Everything else → nginx HTTPS (Unix socket)
      # `proxy_protocol` applies to every backend, so each must accept the PROXY header.
      streamConfig = lib.mkIf xrayEnabled ''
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

      # --------------------------------------------------------------------------------------------
      # Virtual hosts
      # --------------------------------------------------------------------------------------------
      # Default: drop unmatched hosts and bare IP probes
      virtualHosts."_" = repoLib.nginx.mkVhost {
        inherit config;
        default = true;
        locations."/".return = "444";
      };

      # Xray REALITY fallback (serves only the configured REALITY SNI host)
      virtualHosts.${realitySniHost} = lib.mkIf xrayEnabled (
        repoLib.nginx.mkVhost {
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
        }
      );

      # Xray WebSocket proxy (with Cloudflare CDN)
      # WebSocket avoids false positives that Cloudflare's DDoS protection raises against gRPC.
      virtualHosts."${config.networking.hostName}-cdn.hakula.xyz" = lib.mkIf xrayEnabled (
        repoLib.nginx.mkVhost {
          inherit config;
          cloudflare = true;
          http2 = false;

          locations."/ws" = {
            proxyPass = xrayWsUpstream;
            proxyWebsockets = true;
            extraConfig = ''
              proxy_redirect off;
              proxy_connect_timeout 60s;
              proxy_send_timeout 60s;
              proxy_read_timeout 300s;
            '';
          };

          locations."/" = {
            return = "302 https://hakula.xyz";
          };
        }
      );
    };
  };
}
