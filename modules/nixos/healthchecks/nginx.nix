# ==================================================================================================
# Healthchecks - Nginx Virtual Host
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  tailscale,
  ...
}:

let
  cfg = config.hakula.services.healthchecks;
  upstream = "http://127.0.0.1:${toString cfg.port}";
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    services.nginx.virtualHosts.${cfg.domain} = repoLib.nginx.mkVhost {
      inherit config;
      extraConfig = repoLib.nginx.mkTailscaleAllow tailscale;

      locations."/".proxyPass = upstream;
    };
  };
}
