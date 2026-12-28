# ==================================================================================================
# Clash - Nginx Virtual Host
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  domains,
  servers,
  ...
}:

let
  cfg = config.hakula.services.clashGenerator;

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
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    users.users.nginx.extraGroups = [
      "clashgen"
    ];

    services.nginx.virtualHosts."clash.hakula.xyz" = repoLib.nginx.mkVhost {
      inherit config;
      cloudflare = true;
      extraConfig = ''
        absolute_redirect off;
        access_log off;
      '';

      locations = hostedRuleLocations // {
        "~ ^/[0-9a-f-]+\\.yaml$" = {
          root = "/var/lib/clash-generator";
          extraConfig = ''
            default_type application/x-yaml;
            add_header Content-Disposition 'attachment; filename="clash.yaml"';
          ''
          + repoLib.nginx.noCache;
        };

        "~ ^/[0-9a-f-]+-[a-z0-9-]+\\.stoverride$" = {
          root = "/var/lib/clash-generator";
          extraConfig = ''
            default_type "text/yaml; charset=utf-8";
          ''
          + repoLib.nginx.noCache;
        };

        "/" = {
          return = "404";
        };
      };
    };
  };
}
