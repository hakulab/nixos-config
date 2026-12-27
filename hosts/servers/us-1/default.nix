# ==================================================================================================
# US-1 Host Configuration
# ==================================================================================================

{
  lib,
  keys,
  repo,
  hostName,
  ...
}:

{
  imports = [
    repo.profiles.platform.cloudcone-sc2
    repo.profiles.role.server
  ];

  # ------------------------------------------------------------------------------------------------
  # Generation Management
  # ------------------------------------------------------------------------------------------------
  boot.loader.grub.configurationLimit = lib.mkForce 10;

  # ------------------------------------------------------------------------------------------------
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking = {
    inherit hostName;

    interfaces.ens3 = {
      ipv4.addresses = [
        {
          address = "148.135.55.79";
          prefixLength = 25;
        }
      ];

      ipv6.addresses = [
        {
          address = "2607:f130:0:10d::7f";
          prefixLength = 64;
        }
        {
          address = "2607:f130:0:10d::80";
          prefixLength = 64;
        }
        {
          address = "2607:f130:0:10d::81";
          prefixLength = 64;
        }
      ];
    };

    defaultGateway = "148.135.55.1";
    defaultGateway6 = "2607:f130:0:10d::1";
  };

  # ------------------------------------------------------------------------------------------------
  # Access (SSH)
  # ------------------------------------------------------------------------------------------------
  hakula.access.ssh.authorizedKeys = [
    keys.users.cloudcone
  ];

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.backup = {
    enable = true;
    b2Bucket = "hakula-backup";

    b2Mirrors.hakula = {
      enable = true;
      bucket = "hakula";
      heartbeatUrlSecret = "backup/b2-mirror/hakula/heartbeat-url";
    };

    mail = {
      enable = true;
      schedule = "*-*-* 06:00:00";
      heartbeatUrlSecret = "backup/mail/heartbeat-url";
      accounts = {
        gmail = {
          host = "imap.gmail.com";
          user = "hakula139@gmail.com";
          patterns = [ "[Gmail]/All Mail" ];
        };
        hakula = {
          host = "imap.exmail.qq.com";
          user = "i@hakula.xyz";
        };
        qq = {
          host = "imap.qq.com";
          user = "hakula139@qq.com";
        };
      };
    };

    peertube = {
      enable = true;
      schedule = "*-*-* 03:00:00";
    };
  };

  hakula.services.peertube = {
    enable = true;
    b2Bucket = "hakula-videos";
  };

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = "25.05";
}
