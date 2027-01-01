# ==================================================================================================
# Heartbeat Helpers
# ==================================================================================================

{
  lib,
  mkNuCommand,
  systemd,
}:

let
  mkHeartbeatCommand =
    {
      pkgs,
      name,
      urlFile ? null,
      failed ? false,
    }:
    mkNuCommand {
      inherit pkgs name;
      script = ./report.nu;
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
  inherit mkHeartbeatCommand;

  mkHeartbeatServices =
    {
      pkgs,
      prefix,
      label,
      urlFile,
      servicePrefix ? prefix,
      user ? null,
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
          description = "Report that ${label} ${result} to heartbeat endpoint";
          serviceConfig =
            systemd.hardening
            // {
              Type = "oneshot";
              UMask = "0077";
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
        ${succeeded} = mkService "succeeded";
        ${failed} = mkService "failed";
      };
      unitConfig = {
        OnSuccess = [ "${succeeded}.service" ];
        OnFailure = [ "${failed}.service" ];
      };
    };

  mkHttpHeartbeat =
    {
      pkgs,
      name,
      label,
      healthUrl,
      urlFile,
      afterUnits ? [ ],
    }:
    let
      command = mkNuCommand {
        inherit pkgs name;
        script = ./http.nu;
        runtimeInputs = [ pkgs.curl ];
        flags = {
          health-url = healthUrl;
        };
      };
    in
    {
      services.${name} = {
        description = "Report ${label} liveness to heartbeat endpoint";

        after = [ "network-online.target" ] ++ afterUnits;
        wants = [ "network-online.target" ];

        serviceConfig = systemd.hardening // {
          Type = "oneshot";
          DynamicUser = true;
          LoadCredential = "heartbeat-url:${urlFile}";
          ExecStart = lib.concatStringsSep " " [
            (lib.getExe command)
            "--url-file"
            "%d/heartbeat-url"
          ];
        };
      };

      timers.${name} = {
        description = "Timer for ${label} liveness heartbeat";
        wantedBy = [ "timers.target" ];

        timerConfig = {
          OnBootSec = "1min";
          OnUnitActiveSec = "60s";
          AccuracySec = "10s";
        };
      };
    };

  mkPingUrl =
    {
      domain,
      pingKeyPlaceholder,
      slug,
    }:
    "https://${domain}/ping/${pingKeyPlaceholder}/${slug}";
}
