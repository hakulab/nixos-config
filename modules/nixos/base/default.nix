# ==================================================================================================
# NixOS Base System
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  isDesktop,
  ...
}:

let
  cfg = config.hakula;
  sshCfg = cfg.access.ssh;
  userConfig = config.users.users.${cfg.user.name};

  packages = repoLib.packagesFor pkgs;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = {
    # ----------------------------------------------------------------------------------------------
    # Core System
    # ----------------------------------------------------------------------------------------------
    i18n = {
      defaultLocale = "en_US.UTF-8";
      supportedLocales = [
        "en_US.UTF-8/UTF-8"
      ];
      extraLocaleSettings.LC_ALL = "en_US.UTF-8";
    };

    console.keyMap = "us";

    # ----------------------------------------------------------------------------------------------
    # Boot & Kernel
    # ----------------------------------------------------------------------------------------------
    boot.kernel.sysctl = {
      # TCP BBR: Better throughput on high-latency / lossy networks
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr";

      "vm.swappiness" = 10;
      "vm.vfs_cache_pressure" = 50;
    };

    # ----------------------------------------------------------------------------------------------
    # Disk Optimization
    # ----------------------------------------------------------------------------------------------
    services.journald.settings.Journal = {
      SystemMaxUse = "500M";
      MaxRetentionSec = "14day";
    };

    # /tmp and /var/tmp age by ctime and mtime, and directories by birth time and mtime, since
    # read-only traversals (du, ripgrep, backup scans) renew atime. Replacing the stock tmp.conf
    # prevents a duplicate /tmp rule.
    environment.etc."tmpfiles.d/tmp.conf".text = ''
      q /tmp 1777 root root cmBM:3d
      q /var/tmp 1777 root root cmBM:10d
    '';

    # ----------------------------------------------------------------------------------------------
    # Users & Security
    # ----------------------------------------------------------------------------------------------
    hakula.user.group = userConfig.group;

    users.defaultUserShell = pkgs.zsh;

    users.users = lib.mkMerge [
      {
        root.openssh.authorizedKeys.keys = sshCfg.authorizedKeys;
      }

      {
        # Root lingers too, so /run/user/<uid> exists for shells outside a login session, such as
        # docker exec. Home Manager's tmux secureSocket puts its socket there.
        ${cfg.user.name}.linger = true;
      }

      (lib.mkIf (cfg.user.name != "root") {
        ${cfg.user.name} = {
          isNormalUser = true;
          extraGroups = [
            "wheel"
          ];
          openssh.authorizedKeys.keys = sshCfg.authorizedKeys;
        };
      })
    ];

    security.sudo.wheelNeedsPassword = false;

    # ----------------------------------------------------------------------------------------------
    # Systemd
    # ----------------------------------------------------------------------------------------------
    # logind starts a user manager once while the user stays tracked, and linger keeps the user
    # tracked, so only systemd can bring back a manager that dies.
    systemd.services."user@" = repoLib.systemd.restartUnit;

    # ----------------------------------------------------------------------------------------------
    # Environment
    # ----------------------------------------------------------------------------------------------
    environment.variables = lib.optionalAttrs config.security.pki.installCACerts {
      # uv's Python builds use upstream OpenSSL paths instead of the NixOS CA bundle.
      SSL_CERT_FILE = lib.mkDefault "\${SSL_CERT_FILE-${config.security.pki.caBundle}}";
    };

    # ----------------------------------------------------------------------------------------------
    # Fonts
    # ----------------------------------------------------------------------------------------------
    fonts = lib.mkIf isDesktop {
      packages = packages.fonts;
      fontconfig.enable = true;
    };
  };
}
