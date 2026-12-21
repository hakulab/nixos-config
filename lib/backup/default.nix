# ==================================================================================================
# Backup Helpers
# ==================================================================================================

{
  lib,
  mkNuCommand,
}:

let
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
in
{
  inherit mkHeartbeatCommand;

  mkHeartbeatServices =
    {
      pkgs,
      prefix,
      label,
      urlFile,
      servicePrefix ? prefix,
      user ? null,
      failureOnly ? false,
    }:
    let
      succeeded = "${servicePrefix}-succeeded";
      failed = "${servicePrefix}-failed";

      mkService = result: {
        description = "Report that ${label} ${result} to heartbeat URL";
        serviceConfig = {
          Type = "oneshot";
          PrivateTmp = true;
          UMask = "0077";
          ExecStart = lib.getExe (mkHeartbeatCommand {
            inherit pkgs urlFile;
            name = "${prefix}-${result}";
            failed = result == "failed";
          });
        }
        // lib.optionalAttrs (user != null) {
          User = user;
          Group = user;
        };
      };
    in
    {
      services = {
        ${failed} = mkService "failed";
      }
      // lib.optionalAttrs (!failureOnly) {
        ${succeeded} = mkService "succeeded";
      };
      unitConfig = {
        OnFailure = [ "${failed}.service" ];
      }
      // lib.optionalAttrs (!failureOnly) {
        OnSuccess = [ "${succeeded}.service" ];
      };
    };
}
