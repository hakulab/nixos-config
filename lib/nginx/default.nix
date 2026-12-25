# ==================================================================================================
# Nginx Helper Library
# ==================================================================================================

{
  lib,
}:

let
  cloudflareOriginCA = ./origin-pull-ca.pem;

  noBuffering = ''
    proxy_buffering off;
    proxy_request_buffering off;
    proxy_max_temp_file_size 0;
  '';
in
{
  # ------------------------------------------------------------------------------------------------
  # Virtual host builders
  # ------------------------------------------------------------------------------------------------
  mkVhost =
    {
      config,
      cloudflare ? false,
      extraConfig ? "",
      ...
    }@args:
    let
      xrayEnabled = config.hakula.services.xray.enable;
      vhostArgs = builtins.removeAttrs args [
        "config"
        "cloudflare"
        "extraConfig"
      ];

      baseExtraConfig = ''
        ssl_stapling off;
      ''
      + lib.optionalString cloudflare (
        ''
          ssl_client_certificate ${cloudflareOriginCA};
          ssl_verify_client on;
          real_ip_header CF-Connecting-IP;
        ''
        + lib.optionalString (!xrayEnabled) ''
          # Safe strictly because ssl_verify_client authenticates Cloudflare as the only peer.
          set_real_ip_from 0.0.0.0/0;
          set_real_ip_from ::/0;
        ''
      );
    in
    {
      useACMEHost = "hakula.xyz";
      onlySSL = true;
      http2 = true;
      listen =
        if xrayEnabled then
          [
            {
              addr = "unix:${config.hakula.network.internalHttpsSocket}";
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
    }
    // vhostArgs
    // {
      extraConfig = baseExtraConfig + extraConfig;
    };

  mkTailscaleAllow = tailscale: ''
    allow ${tailscale.ipv4Cidr};
    allow ${tailscale.ipv6Cidr};
    allow 127.0.0.1;
    allow ::1;
    deny all;
  '';

  mkWebsocketLocation = proxyPass: {
    inherit proxyPass;
    proxyWebsockets = true;
    extraConfig = noBuffering + ''
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
    '';
  };

  # ------------------------------------------------------------------------------------------------
  # Shared directives
  # ------------------------------------------------------------------------------------------------
  inherit noBuffering;

  longTimeout = ''
    client_body_timeout 300s;
    proxy_send_timeout 600s;
    proxy_read_timeout 600s;
  '';

  noCache = ''
    add_header Cache-Control 'no-cache, no-store, must-revalidate' always;
    add_header Pragma 'no-cache' always;
    add_header Expires '0' always;
  '';
}
