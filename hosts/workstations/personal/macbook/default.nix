# ==================================================================================================
# MacBook Darwin Configuration
# ==================================================================================================

# cspell:ignoreRegExp /&[A-Za-z0-9+,]+-/g

{
  pkgs,
  repo,
  hostName,
  displayName,
  ...
}:

let
  # QQ Mail IMAP only allows single-level folders under `其他文件夹` (RFC 3501 modified UTF-7).
  qqArchiveRoot = "&UXZO1mWHTvZZOQ-";
in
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
  # Nix
  # ------------------------------------------------------------------------------------------------
  hakula.nix.extraCaches = [ "niks3-private" ];
  nix.settings.always-allow-substitutes = true;

  # ------------------------------------------------------------------------------------------------
  # Packages
  # ------------------------------------------------------------------------------------------------
  environment.systemPackages = [
    pkgs.peertube-runner
    pkgs.thaw
  ];

  # ------------------------------------------------------------------------------------------------
  # LLM Assistants
  # ------------------------------------------------------------------------------------------------
  agents = {
    computerUse.enable = true;
    desktopApps = {
      antigravity.enable = true;
      chatgpt.enable = true;
      grokBuild.enable = true;
    };
  };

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

    hakula.mailArchive = {
      enable = true;

      target = {
        host = "imap.qq.com";
        user = "hakula139@qq.com";
        passwordSecret = "mail-archive/qq-password";
      };

      jobs = {
        hakula = {
          host = "imap.exmail.qq.com";
          user = "i@hakula.xyz";
          passwordSecret = "mail-archive/hakula-password";

          folders = {
            "${qqArchiveRoot}/Archive" = "${qqArchiveRoot}/Archive - Hakula - Inbox";
            "INBOX" = "${qqArchiveRoot}/Archive - Hakula - Inbox";
            "Sent Messages" = "${qqArchiveRoot}/Archive - Hakula - Sent";
          };
        };

        qq.folders.INBOX = "${qqArchiveRoot}/Archive - QQ - Inbox";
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
