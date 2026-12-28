# ==================================================================================================
# Backup Helpers
# ==================================================================================================

{
  lib,
  mkNuCommand,
  systemd,
}:

let
  defaultRetention = {
    daily = 7;
    weekly = 4;
    monthly = 6;
  };

  mkPruneOpts =
    {
      daily ? defaultRetention.daily,
      weekly ? defaultRetention.weekly,
      monthly ? defaultRetention.monthly,
    }:
    lib.cli.toCommandLineGNU { } {
      keep-daily = daily;
      keep-weekly = weekly;
      keep-monthly = monthly;
    };

  defaultPruneOpts = mkPruneOpts { };

  mkHeartbeatCommand =
    {
      pkgs,
      name,
      urlFile ? null,
      failed ? false,
    }:
    mkNuCommand {
      inherit pkgs name;
      script = ./heartbeat.nu;
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
      ]
      ++ lib.optionals (failed && pkgs.stdenv.hostPlatform.isLinux) [ pkgs.systemd ];
      flags =
        lib.optionalAttrs (urlFile != null) {
          url-file = urlFile;
        }
        // lib.optionalAttrs failed {
          failed = true;
        };
    };
in
{
  inherit
    defaultPruneOpts
    defaultRetention
    mkHeartbeatCommand
    mkPruneOpts
    ;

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

      mkService =
        result:
        let
          isFailed = result == "failed";
        in
        {
          description = "Report that ${label} ${result} to Better Stack heartbeat";
          serviceConfig =
            systemd.hardening
            // {
              Type = "oneshot";
              UMask = "0077";
              PrivateDevices = true;
              LoadCredential = "heartbeat-url:${urlFile}";
              ExecStart = lib.concatStringsSep " " [
                (lib.getExe (mkHeartbeatCommand {
                  inherit pkgs;
                  name = "${prefix}-${result}";
                  failed = isFailed;
                }))
                "--url-file"
                "%d/heartbeat-url"
              ];
            }
            // (
              if user != null then
                {
                  User = user;
                  Group = user;
                }
              else
                {
                  DynamicUser = true;
                }
            )
            // lib.optionalAttrs isFailed {
              SupplementaryGroups = [ "systemd-journal" ];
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
