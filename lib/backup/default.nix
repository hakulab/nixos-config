# ==================================================================================================
# Backup Helpers
# ==================================================================================================

{
  lib,
  mkNuCommand,
}:

{
  mkHeartbeatCommand =
    {
      pkgs,
      name,
      urlFile,
      failed ? false,
    }:
    mkNuCommand {
      inherit pkgs name;
      script = ./heartbeat.nu;
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
      ]
      ++ lib.optionals failed [ pkgs.systemd ];
      flags = {
        url-file = urlFile;
      }
      // lib.optionalAttrs failed {
        failed = true;
      };
    };
}
