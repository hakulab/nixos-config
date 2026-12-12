# ==================================================================================================
# Mihomo (Clash-Compatible Proxy Daemon)
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  corpHosts,
  tailscale,
  hostType,
  ...
}:

let
  esc = lib.escapeShellArg;

  cfg = config.hakula.services.mihomo;
  label = config.launchd.daemons.mihomo.serviceConfig.Label;
  firewallEnabled = cfg.tun.enable && (config.networking.applicationFirewall.enable == true);

  packages = repoLib.mihomo.mkPackages {
    inherit
      pkgs
      cfg
      corpHosts
      tailscale
      hostType
      ;
    secretFile = config.sops.secrets.mihomo-secret.path;
    subscriptionUrlFile = config.sops.secrets.mihomo-subscription-url.path;
    tailscaleSocksPort =
      if config.hakula.services.tailscale.enable then
        config.hakula.services.tailscale.socksPort
      else
        null;
  };

  allowFirewall = lib.getExe (
    repoLib.mkNuCommand {
      inherit pkgs;
      name = "mihomo-allow-firewall";
      script = ./allow-firewall.nu;
      flags.mihomo-bin = packages.bin;
    }
  );

  updateScript = pkgs.writeShellScript "mihomo-update" ''
    set -euo pipefail

    ${lib.getExe packages.update}

    [[ -f ${esc repoLib.mihomo.updatedMarker} ]] || exit 0
    /bin/launchctl kill SIGHUP ${esc "system/${label}"}
    ${lib.getExe' pkgs.coreutils "rm"} -f ${esc repoLib.mihomo.updatedMarker}
  '';
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.mihomo = repoLib.mihomo.mkOptions;

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # ------------------------------------------------------------------------------------------
        # Directory management
        # ------------------------------------------------------------------------------------------
        system.activationScripts.preActivation.text = lib.mkAfter ''
          install -dm0755 /var/lib
          install -dm0700 ${esc repoLib.mihomo.stateDir}
        '';

        # ------------------------------------------------------------------------------------------
        # Secrets
        # ------------------------------------------------------------------------------------------
        sops.secrets.mihomo-secret = repoLib.secrets.mkSecret {
          name = "mihomo/secret";
          group = "wheel";
        };

        sops.secrets.mihomo-subscription-url = repoLib.secrets.mkSecret {
          name = "mihomo/subscription-url";
          group = "wheel";
        };

        # ------------------------------------------------------------------------------------------
        # Networking
        # ------------------------------------------------------------------------------------------
        networking.dns = lib.mkIf cfg.tun.enable [
          "223.5.5.5"
          "119.29.29.29"
        ];

        # ------------------------------------------------------------------------------------------
        # Launchd daemons
        # ------------------------------------------------------------------------------------------
        launchd.daemons.mihomo = {
          command = lib.escapeShellArgs packages.startCommand;

          serviceConfig = {
            RunAtLoad = true;
            KeepAlive = true;
            ThrottleInterval = 30;
            Umask = 63;
            StandardOutPath = "/var/log/mihomo.log";
            StandardErrorPath = "/var/log/mihomo.log";
          };
        };

        launchd.daemons.mihomo-update = {
          command = "${updateScript}";

          serviceConfig = {
            StartCalendarInterval = [
              {
                Hour = 4;
                Minute = 0;
              }
            ];

            Umask = 63;
            StandardOutPath = "/var/log/mihomo-update.log";
            StandardErrorPath = "/var/log/mihomo-update.log";
          };
        };
      }

      # System TUN redirects flows to a local BSD socket listener inside the unsigned Nix store
      # binary, so allow it before launchd starts and prune stale store entries afterward.
      (lib.mkIf firewallEnabled {
        system.activationScripts.preActivation.text = lib.mkAfter "${allowFirewall} allow\n";
        system.activationScripts.postActivation.text = lib.mkAfter "${allowFirewall} prune\n";
      })
    ]
  );
}
