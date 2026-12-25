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
  cfg = config.hakula.services.nginx;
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
    systemd.services.nginx = repoLib.systemd.restartUnit;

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

      commonHttpConfig = ''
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

      # Default: drop unmatched hosts and bare IP probes
      virtualHosts."_" = repoLib.nginx.mkVhost {
        inherit config;
        default = true;
        locations."/".return = "444";
      };
    };
  };
}
