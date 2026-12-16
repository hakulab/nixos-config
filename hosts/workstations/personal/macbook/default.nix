# ==================================================================================================
# MacBook Darwin Configuration
# ==================================================================================================

{
  pkgs,
  repo,
  hostName,
  displayName,
  ...
}:

{
  imports = [
    repo.modules.darwin
    repo.profiles.role.workstation
  ];

  # ------------------------------------------------------------------------------------------------
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking = {
    inherit hostName;
    computerName = displayName;
    localHostName = hostName;
    knownNetworkServices = [
      "USB 10/100/1000 LAN"
      "Wi-Fi"
      "Thunderbolt Bridge"
    ];
  };

  # ------------------------------------------------------------------------------------------------
  # Packages
  # ------------------------------------------------------------------------------------------------
  environment.systemPackages = [
    pkgs.peertube-runner
  ];

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.aria2 = {
    enable = true;
    webUi.enable = true;
  };
  hakula.services.beszel.agent.enable = true;
  hakula.services.mihomo = {
    enable = true;
    tun.enable = true;
  };
  hakula.services.openssh.enable = true;
  hakula.services.tailscale.enable = true;
  hakula.services.tunnel.enable = true;

  # ------------------------------------------------------------------------------------------------
  # Home Manager Overrides
  # ------------------------------------------------------------------------------------------------
  home-manager.users.hakula = {
    agents.claude-code.auth.defaultProfile = "official";
    agents.proxy.enable = true;

    # Populate mail-archive/hakula-password and mail-archive/qq-password in secrets/macbook.yaml
    # and verify folders via `mail-archive --list-folders` / `--dry-run` before `schedule.enable`.
    hakula.mailArchive = {
      enable = false;
      schedule.enable = false;
      jobs = {
        hakula = {
          source = {
            host = "imap.exmail.qq.com";
            user = "i@hakula.xyz";
            passwordSecret = "mail-archive/hakula-password";
          };

          target = {
            host = "imap.qq.com";
            user = "1517242376@qq.com";
            passwordSecret = "mail-archive/qq-password";
          };

          minAgeDays = 365;
          maxMessagesPerSecond = 5;

          folders = [
            {
              from = "INBOX";
              to = "Archive/Hakula/Inbox";
            }

            {
              from = "Archive";
              to = "Archive/Hakula/Inbox";
            }

            {
              from = "Sent Messages";
              to = "Archive/Hakula/Sent";
            }

            {
              from = "Others";
              to = "Archive/Hakula/Others";
              recursive = true;
            }
          ];
        };

        qq = {
          source = {
            host = "imap.qq.com";
            user = "1517242376@qq.com";
            passwordSecret = "mail-archive/qq-password";
          };

          target = {
            host = "imap.qq.com";
            user = "1517242376@qq.com";
            passwordSecret = "mail-archive/qq-password";
          };

          minAgeDays = 365;
          maxMessagesPerSecond = 5;

          folders = [
            {
              from = "INBOX";
              to = "Archive/QQ/Inbox";
            }
          ];
        };
      };
    };

    hakula.nix.configPath = "/Users/hakula/GitHub/nixos-config";

    hakula.rclone = {
      enable = true;
      mounts = {
        Hakula-Cloud.remote = "hakula_cloud:";
        BMS.remote = "bms:";

        B2 = {
          remote = "b2:hakula";
          cacheMode = "full";
        };
      };
    };

    services.listenbrainz-scrobbler.enable = true;
  };

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = 6;
}
