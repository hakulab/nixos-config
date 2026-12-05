# ==================================================================================================
# Cursor Remote Server
# ==================================================================================================

{
  pkgs,
  lib,
  repoLib,
  machineSettingsJson,
  proxyCfg,
}:

let
  # Cursor's remote server skips shell startup scripts, so set up its environment here before it
  # launches the extension host.
  serverEnvSetup = pkgs.writeText "cursor-server-env-setup" ''
    [ -r /etc/set-environment ] && . /etc/set-environment

    export TMUX_TMPDIR="''${XDG_RUNTIME_DIR:-"/run/user/$(id -u)"}"

    ${lib.optionalString proxyCfg.enable (repoLib.proxy.mkProxyScript proxyCfg)}
  '';
in
{
  ".cursor-server/data/Machine/settings.json".source = machineSettingsJson;
  ".cursor-server/server-env-setup".source = serverEnvSetup;
}
