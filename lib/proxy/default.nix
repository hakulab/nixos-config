# ==================================================================================================
# Proxy Helper Library
# ==================================================================================================

{
  lib,
  telemetry,
}:

let
  defaultUrl = "http://127.0.0.1:7897";

  proxyVars = [
    "HTTP_PROXY"
    "http_proxy"
    "HTTPS_PROXY"
    "https_proxy"
  ];

  baseNoProxy = [
    "localhost"
    "127.0.0.1"
    "10.0.0.0/8"
  ];

  renderNoProxy = proxyCfg: lib.concatStringsSep "," (lib.unique (baseNoProxy ++ proxyCfg.noProxy));

  mkProxyScript =
    proxyCfg:
    let
      noProxy = lib.escapeShellArg (renderNoProxy proxyCfg);
      secretFile = lib.escapeShellArg proxyCfg.secretUrlFile;
      readUrl =
        if proxyCfg.secretUrlFile != null then
          ''
            if [ -r ${secretFile} ]; then
              proxy_url=$(cat ${secretFile})
            else
              proxy_url=
            fi''
        else
          "proxy_url=${lib.escapeShellArg proxyCfg.url}";
    in
    ''
      ${readUrl}

      if [ -n "$proxy_url" ]; then
        export HTTP_PROXY="$proxy_url"
        export http_proxy="$proxy_url"
        export HTTPS_PROXY="$proxy_url"
        export https_proxy="$proxy_url"
      fi
      unset proxy_url

      export NO_PROXY=${noProxy}
      export no_proxy=${noProxy}
    '';
in
{
  inherit
    defaultUrl
    mkProxyScript
    proxyVars
    renderNoProxy
    ;

  rules = import ./rules.nix { inherit lib telemetry; };
}
