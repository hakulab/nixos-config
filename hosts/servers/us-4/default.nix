# ==================================================================================================
# US-4 Host Configuration
# ==================================================================================================

{
  keys,
  repo,
  hostName,
  ...
}:

{
  imports = [
    repo.profiles.platform.dmit
    repo.profiles.role.server
  ];

  # ------------------------------------------------------------------------------------------------
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking.hostName = hostName;

  # ------------------------------------------------------------------------------------------------
  # Access (SSH)
  # ------------------------------------------------------------------------------------------------
  hakula.access.ssh.authorizedKeys = [
    keys.users.dmit
  ];

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.aria2 = {
    enable = true;
    rpcSecret = "us-4/aria2/rpc-secret";
  };

  hakula.services.backup = {
    enable = true;
    b2Bucket = "hakula-backup";
    beszel.enable = true;
    cloudreve.enable = true;
    umami.enable = true;
    wakapi.enable = true;
  };

  hakula.services.beszel.hub.enable = true;
  hakula.services.clashGenerator.enable = true;

  hakula.services.cloudreve = {
    enable = true;
    umami = {
      enable = true;
      workerHost = "b2.hakula.xyz";
    };
  };

  hakula.services.niks3 = {
    enable = true;
    s3.endpoint = "d9f3ff9721b3da6e674c0ce9db8b468e.r2.cloudflarestorage.com";

    instances = {
      niks3 = {
        port = 5751;
        bucket = "nix-cache";
        githubOwners = [ "hakulab" ];
      };

      niks3-private = {
        port = 5752;
        bucket = "nix-cache-private";
        readProxy.enable = true;
      };
    };
  };

  hakula.services.postgresql.enable = true;
  hakula.services.tailscale.derper.enable = true;
  hakula.services.umami.enable = true;

  hakula.services.wakapi = {
    enable = true;
    allowSignup = true;
  };

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = "25.11";
}
