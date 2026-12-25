# ==================================================================================================
# Vaultwarden - Nginx Virtual Host
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.vaultwarden;
  upstream = "http://127.0.0.1:${toString cfg.port}";

  authLocation = {
    proxyPass = upstream;
    extraConfig = ''
      limit_req zone=vw_auth burst=5 nodelay;
      limit_req_status 429;
    '';
  };
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    services.nginx = {
      commonHttpConfig = lib.mkBefore ''
        limit_req_zone $binary_remote_addr zone=vw_auth:10m rate=5r/m;
        limit_req_zone $binary_remote_addr zone=vw_api:10m rate=30r/s;
      '';

      # Vaultwarden password manager
      virtualHosts.${cfg.domain} = repoLib.nginx.mkVhost {
        inherit config;
        cloudflare = true;
        extraConfig = ''
          client_max_body_size 100M;
        '';

        locations = {
          "^~ /admin" = {
            return = "404";
          };

          "= /identity/connect/token" = authLocation;
          "= /api/accounts/prelogin" = authLocation;
          "^~ /api/two-factor/" = authLocation;

          "/notifications/hub" = {
            proxyPass = upstream;
            proxyWebsockets = true;
            extraConfig = repoLib.nginx.noBuffering + ''
              proxy_read_timeout 3600s;
              proxy_send_timeout 3600s;
            '';
          };

          "/" = {
            proxyPass = upstream;
            extraConfig = ''
              limit_req zone=vw_api burst=60 nodelay;
              limit_req_status 429;
            '';
          };
        };
      };
    };
  };
}
