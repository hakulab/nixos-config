# ==================================================================================================
# Mihomo (Clash-Compatible Proxy Service)
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  tailscale,
  ...
}:

let
  esc = lib.escapeShellArg;

  cfg = config.hakula.services.mihomo;
  systemctl = "${config.systemd.package}/bin/systemctl";

  packages = repoLib.mihomo.mkPackages {
    inherit
      pkgs
      cfg
      tailscale
      ;
    secretFile = config.sops.secrets.mihomo-secret.path;
    subscriptionUrlFile = config.sops.secrets.mihomo-subscription-url.path;
  };

  reloadIfUpdated = pkgs.writeShellScript "mihomo-reload-if-updated" ''
    set -euo pipefail

    [[ -f ${esc repoLib.mihomo.updatedMarker} ]] || exit 0
    ${systemctl} try-reload-or-restart mihomo.service
    ${lib.getExe' pkgs.coreutils "rm"} -f ${esc repoLib.mihomo.updatedMarker}
  '';

  baseHardening = repoLib.systemd.hardening // {
    User = "mihomo";
    Group = "mihomo";
    UMask = "0077";
    StateDirectory = "mihomo";
    StateDirectoryMode = "0700";
    AmbientCapabilities = [ ];
    CapabilityBoundingSet = "";
    RestrictAddressFamilies = [
      "AF_UNIX"
      "AF_INET"
      "AF_INET6"
      "AF_NETLINK"
    ];
  };

  hardening =
    baseHardening
    // lib.optionalAttrs cfg.tun.enable {
      PrivateDevices = false;
      AmbientCapabilities = [ "CAP_NET_ADMIN" ];
      CapabilityBoundingSet = [ "CAP_NET_ADMIN" ];
    };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.mihomo = repoLib.mihomo.mkOptions;

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # User & Group
    # ----------------------------------------------------------------------------------------------
    users.users.mihomo = {
      isSystemUser = true;
      group = "mihomo";
    };

    users.groups.mihomo = { };

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets.mihomo-secret = repoLib.secrets.mkSecret {
      name = "mihomo/secret";
      owner = "mihomo";
      group = "mihomo";
      restartUnits = [ "mihomo.service" ];
    };

    sops.secrets.mihomo-subscription-url = repoLib.secrets.mkSecret {
      name = "mihomo/subscription-url";
      owner = "mihomo";
      group = "mihomo";
      restartUnits = [ "mihomo.service" ];
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd services
    # ----------------------------------------------------------------------------------------------
    systemd.services.mihomo = lib.mkMerge [
      repoLib.systemd.restartUnit

      {
        description = "Mihomo proxy service";
        wantedBy = [
          "multi-user.target"
        ];

        serviceConfig = hardening // {
          Type = "simple";
          ExecStart = lib.concatStringsSep " " packages.startCommand;
          ExecStartPost = "${packages.checkPort} --pid $MAINPID";
          ExecReload = "${lib.getExe' pkgs.coreutils "kill"} -HUP $MAINPID";
        };
      }
    ];

    systemd.services.mihomo-update = {
      description = "Update the mihomo subscription config";

      serviceConfig = baseHardening // {
        Type = "oneshot";
        ExecStart = lib.getExe packages.update;
        ExecStartPost = "+${reloadIfUpdated}";
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd timer
    # ----------------------------------------------------------------------------------------------
    systemd.timers.mihomo-update = {
      description = "Timer for mihomo subscription updates";
      wantedBy = [
        "timers.target"
      ];

      timerConfig = {
        OnCalendar = "*-*-* 04:00:00";
        Persistent = true;
      };
    };
  };
}
