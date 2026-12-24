# ==================================================================================================
# Heartbeat Helpers
# ==================================================================================================

{
  lib,
  mkNuCommand,
  systemd,
}:

{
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
        description = "Report ${label} liveness to Better Stack heartbeat";

        after = [ "network-online.target" ] ++ afterUnits;
        wants = [ "network-online.target" ];

        serviceConfig = systemd.hardening // {
          Type = "oneshot";
          DynamicUser = true;
          PrivateDevices = true;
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
}
