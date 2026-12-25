# ==================================================================================================
# Nginx (Web Server)
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  domains,
  servers,
  tailscale,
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
  niks3Cfg = config.hakula.services.niks3;
  vaultwardenCfg = config.hakula.services.vaultwarden;
  xrayEnabled = config.hakula.services.xray.enable;

  # ------------------------------------------------------------------------------------------------
  # Clash
  # ------------------------------------------------------------------------------------------------
  hostedRuleFiles = repoLib.proxy.rules.mkHostedFiles {
    inherit pkgs domains servers;
  };

  hostedRuleLocations = lib.mapAttrs' (
    name: file:
    lib.nameValuePair "= /rules/${name}" {
      alias = file;
      extraConfig = ''
        access_log /var/log/nginx/access.log main;
        default_type "text/plain; charset=utf-8";
        add_header Cache-Control 'public, max-age=3600, s-maxage=3600';
      '';
    }
  ) hostedRuleFiles;

  # ------------------------------------------------------------------------------------------------
  # Cloudflare
  # ------------------------------------------------------------------------------------------------
  cloudflareOriginCA = ../cloudflare/origin-pull-ca.pem;

  # ------------------------------------------------------------------------------------------------
  # Upstreams
  # ------------------------------------------------------------------------------------------------
  beszelUpstream = "http://127.0.0.1:${toString config.hakula.services.beszel.hub.port}";
  cloudreveUpstream = "http://127.0.0.1:${toString config.hakula.services.cloudreve.port}";
  derperUpstream = "http://127.0.0.1:${toString config.services.tailscale.derper.port}";
  peertubeUpstream = "http://127.0.0.1:${toString config.hakula.services.peertube.port}";
  umamiUpstream = "http://127.0.0.1:${toString config.hakula.services.umami.port}";
  vaultwardenUpstream = "http://127.0.0.1:${toString vaultwardenCfg.port}";
  xrayWsUpstream = "http://unix:${internalWsSocket}";

  # ------------------------------------------------------------------------------------------------
  # Shared Configuration
  # ------------------------------------------------------------------------------------------------
  baseVhostConfig = {
    useACMEHost = "hakula.xyz";
    onlySSL = true;
    http2 = true;
    listen =
      if xrayEnabled then
        [
          {
            addr = "unix:${internalHttpsSocket}";
            ssl = true;
            proxyProtocol = true;
          }
        ]
      else
        [
          {
            addr = "0.0.0.0";
            port = 443;
            ssl = true;
          }
        ]
        ++ lib.optional config.networking.enableIPv6 {
          addr = "[::]";
          port = 443;
          ssl = true;
        };

    extraConfig = ''
      ssl_stapling off;
    '';
  };

  cloudflareVhostConfig = baseVhostConfig // {
    extraConfig =
      baseVhostConfig.extraConfig
      + ''
        ssl_client_certificate ${cloudflareOriginCA};
        ssl_verify_client on;
        real_ip_header CF-Connecting-IP;
      ''
      + lib.optionalString (!xrayEnabled) ''
        # Safe strictly because ssl_verify_client authenticates Cloudflare as the only peer.
        set_real_ip_from 0.0.0.0/0;
        set_real_ip_from ::/0;
      '';
  };

  noBufferingExtraConfig = ''
    proxy_buffering off;
    proxy_request_buffering off;
    proxy_max_temp_file_size 0;
  '';

  longTimeoutExtraConfig = ''
    client_body_timeout 300s;
    proxy_send_timeout 600s;
    proxy_read_timeout 600s;
  '';

  noCacheExtraConfig = ''
    add_header Cache-Control 'no-cache, no-store, must-revalidate' always;
    add_header Pragma 'no-cache' always;
    add_header Expires '0' always;
  '';

  proxyRevalidateExtraConfig = ''
    proxy_hide_header Cache-Control;
    proxy_hide_header Pragma;
    proxy_hide_header Expires;
    add_header Cache-Control 'no-cache, must-revalidate' always;
  '';

  tailscaleAllowExtraConfig = ''
    allow ${tailscale.ipv4Cidr};
    allow ${tailscale.ipv6Cidr};
    allow 127.0.0.1;
    allow ::1;
    deny all;
  '';

  # ------------------------------------------------------------------------------------------------
  # niks3
  # ------------------------------------------------------------------------------------------------
  niks3VirtualHosts = lib.mapAttrs' (
    _: inst:
    let
      vhostBase = if inst.private then baseVhostConfig else cloudflareVhostConfig;
    in
    lib.nameValuePair inst.domain (
      vhostBase
      // {
        extraConfig =
          vhostBase.extraConfig
          + longTimeoutExtraConfig
          + lib.optionalString inst.private tailscaleAllowExtraConfig;

        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString inst.port}";
          extraConfig = noBufferingExtraConfig;
        };
      }
    )
  ) niks3Cfg.instances;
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
      ]
      ++ lib.optional config.hakula.services.clashGenerator.enable "clashgen";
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

    services.nginx = lib.mkMerge [
      {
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
          + lib.optionalString vaultwardenCfg.enable ''
            limit_req_zone $binary_remote_addr zone=vw_auth:10m rate=5r/m;
            limit_req_zone $binary_remote_addr zone=vw_api:10m rate=30r/s;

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

        # ------------------------------------------------------------------------------------------
        # Virtual hosts
        # ------------------------------------------------------------------------------------------
        # Default: drop unmatched hosts and bare IP probes
        virtualHosts."_" = baseVhostConfig // {
          default = true;
          locations."/".return = "444";
        };

        # Xray REALITY fallback (serves only the configured REALITY SNI host)
        virtualHosts.${realitySniHost} = lib.mkIf xrayEnabled (
          baseVhostConfig
          // {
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

        # Beszel monitoring hub (Tailscale-only)
        virtualHosts.${config.hakula.services.beszel.hub.domain} =
          lib.mkIf config.hakula.services.beszel.hub.enable
            (
              baseVhostConfig
              // {
                extraConfig = baseVhostConfig.extraConfig + tailscaleAllowExtraConfig;

                locations."/" = {
                  proxyPass = beszelUpstream;
                  proxyWebsockets = true;
                  extraConfig = noBufferingExtraConfig + ''
                    proxy_read_timeout 3600s;
                    proxy_send_timeout 3600s;
                  '';
                };
              }
            );

        # Clash subscriptions
        virtualHosts."clash.hakula.xyz" = lib.mkIf config.hakula.services.clashGenerator.enable (
          cloudflareVhostConfig
          // {
            extraConfig = cloudflareVhostConfig.extraConfig + ''
              absolute_redirect off;
              access_log off;
            '';

            locations = hostedRuleLocations // {
              "/" = {
                alias = "/var/lib/clash-generator/";
                extraConfig = ''
                  default_type application/x-yaml;
                  add_header Content-Disposition 'attachment; filename="clash.yaml"';
                  ${noCacheExtraConfig}
                '';
              };

              "= /" = {
                return = "404";
              };
            };
          }
        );

        # Cloudreve cloud storage
        virtualHosts."cloud.hakula.xyz" = lib.mkIf config.hakula.services.cloudreve.enable (
          cloudflareVhostConfig
          // {
            extraConfig = cloudflareVhostConfig.extraConfig + longTimeoutExtraConfig;

            locations."/api/v4/file/archive/" = {
              proxyPass = cloudreveUpstream;
              extraConfig = noBufferingExtraConfig;
            };

            locations."/api/v4/file/content/" = {
              proxyPass = cloudreveUpstream;
              extraConfig = noBufferingExtraConfig;
            };

            locations."/api/v4/file/upload" = {
              proxyPass = cloudreveUpstream;
              extraConfig = noBufferingExtraConfig;
            };

            locations."/api/" = {
              proxyPass = cloudreveUpstream;
            };

            locations."/assets/" = {
              proxyPass = cloudreveUpstream;
            };

            locations."/dav" = {
              proxyPass = cloudreveUpstream;
              extraConfig = noBufferingExtraConfig;
            };

            locations."/f/" = {
              proxyPass = cloudreveUpstream;
            };

            locations."= /sw.js" = {
              alias = ./cloudreve-sw-cleanup.js;
              extraConfig = noCacheExtraConfig + ''
                # Persistent no-op SW: clears old Workbox caches on activate and stays registered
                # without a fetch handler so Cloudreve does not re-register its Workbox SW on load.
                default_type application/javascript;
              '';
            };

            locations."/" = {
              proxyPass = cloudreveUpstream;
              extraConfig = proxyRevalidateExtraConfig;
            };
          }
        );

        # Tailscale private DERP relay
        virtualHosts.${config.hakula.services.tailscale.derper.domain} =
          lib.mkIf config.hakula.services.tailscale.derper.enable
            (
              baseVhostConfig
              // {
                http2 = false;

                locations = {
                  "/derp" = {
                    proxyPass = derperUpstream;
                    proxyWebsockets = true;
                    extraConfig = noBufferingExtraConfig + ''
                      proxy_read_timeout 3600s;
                      proxy_send_timeout 3600s;
                    '';
                  };

                  "= /bootstrap-dns" = {
                    proxyPass = derperUpstream;
                  };

                  "= /generate_204" = {
                    proxyPass = derperUpstream;
                  };

                  "/" = {
                    return = "404";
                  };
                };
              }
            );

        # Umami analytics
        virtualHosts."umami.hakula.xyz" = lib.mkIf config.hakula.services.umami.enable (
          cloudflareVhostConfig
          // {
            locations."/" = {
              proxyPass = umamiUpstream;
            };
          }
        );

        # PeerTube (video streaming)
        virtualHosts."v.hakula.xyz" = lib.mkIf config.hakula.services.peertube.enable (
          cloudflareVhostConfig
          // {
            locations."/" = {
              proxyPass = peertubeUpstream;
              proxyWebsockets = true;
              extraConfig = ''
                ${noBufferingExtraConfig}
                client_max_body_size 0;
              '';
            };
          }
        );

        # PeerTube remote runner (Tailscale-only, bypasses Cloudflare)
        virtualHosts."v-direct.hakula.xyz" = lib.mkIf config.hakula.services.peertube.enable (
          baseVhostConfig
          // {
            # All timeouts match PeerTube's http_timeouts.request = "2 hours".
            extraConfig =
              baseVhostConfig.extraConfig
              + ''
                client_header_timeout 7200s;
                client_body_timeout 7200s;
                send_timeout 7200s;
                proxy_send_timeout 7200s;
                proxy_read_timeout 7200s;
              ''
              + tailscaleAllowExtraConfig;

            locations."/api/v1/runners/" = {
              proxyPass = peertubeUpstream;
              extraConfig = ''
                ${noBufferingExtraConfig}
                client_max_body_size 0;
              '';
            };

            locations."/socket.io/" = {
              proxyPass = peertubeUpstream;
              proxyWebsockets = true;
            };

            locations."/" = {
              return = "302 https://v.hakula.xyz$request_uri";
            };
          }
        );

        # Vaultwarden password manager
        virtualHosts.${vaultwardenCfg.domain} = lib.mkIf vaultwardenCfg.enable (
          let
            vaultwardenAuthLocation = {
              proxyPass = vaultwardenUpstream;
              extraConfig = ''
                limit_req zone=vw_auth burst=5 nodelay;
                limit_req_status 429;
              '';
            };
          in
          cloudflareVhostConfig
          // {
            extraConfig = cloudflareVhostConfig.extraConfig + ''
              client_max_body_size 100M;
            '';

            locations = {
              "^~ /admin" = {
                return = "404";
              };

              "= /identity/connect/token" = vaultwardenAuthLocation;
              "= /api/accounts/prelogin" = vaultwardenAuthLocation;
              "^~ /api/two-factor/" = vaultwardenAuthLocation;

              "/notifications/hub" = {
                proxyPass = vaultwardenUpstream;
                proxyWebsockets = true;
                extraConfig = noBufferingExtraConfig + ''
                  proxy_read_timeout 3600s;
                  proxy_send_timeout 3600s;
                '';
              };

              "/" = {
                proxyPass = vaultwardenUpstream;
                extraConfig = ''
                  limit_req zone=vw_api burst=60 nodelay;
                  limit_req_status 429;
                '';
              };
            };
          }
        );

        # Xray WebSocket proxy (with Cloudflare CDN)
        # WebSocket avoids false positives that Cloudflare's DDoS protection raises against gRPC.
        virtualHosts."${config.networking.hostName}-cdn.hakula.xyz" = lib.mkIf xrayEnabled (
          cloudflareVhostConfig
          // {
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
      }

      (lib.mkIf niks3Cfg.enable {
        virtualHosts = niks3VirtualHosts;
      })
    ];
  };
}
