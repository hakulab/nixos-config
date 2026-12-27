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

    gdrive = {
      clientIdSecret = "us-1/gdrive/client-id";
      clientSecretSecret = "us-1/gdrive/client-secret";
      tokenSecret = "us-1/gdrive/token";
    };

    peertube = {
      enable = true;
      schedule = "*-*-* 03:00:00";
    };

    b2Mirrors.hakula = {
      enable = true;
      bucket = "hakula";
      schedule = "*-*-* 04:30:00";
      b2AccessKeyIdSecret = "us-1/b2-mirror/hakula-key-id";
      b2SecretAccessKeySecret = "us-1/b2-mirror/hakula-app-key";
      cryptPasswordSecret = "us-1/b2-mirror/hakula-crypt-password";
      cryptSaltSecret = "us-1/b2-mirror/hakula-crypt-salt";
      heartbeatUrlSecret = null;
    };

    mail = {
      enable = true;
      schedule = "*-*-* 06:00:00";
      passwordSecret = "us-1/mail/restic-password";
      heartbeatUrlSecret = null;
      accounts = {
        qq = {
          host = "imap.qq.com";
          user = "1517242376@qq.com";
          passwordSecret = "us-1/mail/qq-password";
        };
        hakula = {
          host = "imap.exmail.qq.com";
          user = "i@hakula.xyz";
          passwordSecret = "us-1/mail/hakula-password";
        };
        gmail = {
          host = "imap.gmail.com";
          user = "hakula139@gmail.com";
          passwordSecret = "us-1/mail/gmail-password";
          patterns = [ "[Gmail]/All Mail" ];
        };
      };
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
