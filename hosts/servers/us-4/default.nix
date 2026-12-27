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
    cloudreve.enable = true;
    umami.enable = true;
    wakapi.enable = true;
  };

  hakula.services.clashGenerator.enable = true;

  hakula.services.cloudreve = {
    enable = true;
    umami = {
      enable = true;
      workerHost = "b2.hakula.xyz";
    };
  };

  hakula.services.postgresql.enable = true;
  hakula.services.tailscale.derper.enable = true;
  hakula.services.umami.enable = true;
  hakula.services.wakapi.enable = true;

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = "25.11";
}
