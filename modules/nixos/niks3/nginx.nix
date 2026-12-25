# ==================================================================================================
# niks3 - Nginx Virtual Hosts
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  tailscale,
  ...
}:

let
  cfg = config.hakula.services.niks3;
in
{
  config = lib.mkIf (cfg.enable && config.hakula.services.nginx.enable) {
    services.nginx.virtualHosts = lib.mapAttrs' (
      _: inst:
      lib.nameValuePair inst.domain (
        repoLib.nginx.mkVhost {
          inherit config;
          cloudflare = !inst.private;
          extraConfig =
            repoLib.nginx.longTimeout
            + lib.optionalString inst.private (repoLib.nginx.mkTailscaleAllow tailscale);

          locations."/" = {
            proxyPass = "http://127.0.0.1:${toString inst.port}";
            extraConfig = repoLib.nginx.noBuffering;
          };
        }
      )
    ) cfg.instances;
  };
}
