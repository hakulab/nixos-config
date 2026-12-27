# ==================================================================================================
# Internal Network
# ==================================================================================================
# Shared socket paths and SNI settings used across nginx, Xray, and Clash.
# ==================================================================================================

{
  lib,
  ...
}:

{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.network = {
    internalHttpsSocket = lib.mkOption {
      type = lib.types.str;
      default = "/run/nginx/https.sock";
      readOnly = true;
      description = "Unix socket for nginx HTTPS";
    };

    internalRealitySocket = lib.mkOption {
      type = lib.types.str;
      default = "/run/xray/reality.sock";
      readOnly = true;
      description = "Unix socket for the Xray REALITY inbound";
    };

    internalWsSocket = lib.mkOption {
      type = lib.types.str;
      default = "/run/xray/ws.sock";
      readOnly = true;
      description = "Unix socket for the Xray WebSocket inbound";
    };

    realitySniHost = lib.mkOption {
      type = lib.types.str;
      default = "hakula.xyz";
      readOnly = true;
      description = ''
        REALITY SNI host used for TLS camouflage in Xray and SNI-based routing in nginx.
        Steal-oneself: this is our own domain, so Xray's REALITY `dest` borrows the local nginx
        certificate instead of a third-party site.
      '';
    };
  };
}
