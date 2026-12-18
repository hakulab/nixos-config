# ==================================================================================================
# US-2 Host Configuration
# ==================================================================================================

{
  config,
  keys,
  repo,
  hostName,
  ...
}:

{
  imports = [ repo.profiles.platform.gce ];

  # ------------------------------------------------------------------------------------------------
  # Storage
  # ------------------------------------------------------------------------------------------------
  disko.devices.disk.main.device = "/dev/disk/by-id/scsi-0Google_PersistentDisk_us-2";

  # ------------------------------------------------------------------------------------------------
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking = {
    inherit hostName;
    domain = "hakula.xyz";
    firewall = {
      enable = true;
      # GCP VPC restricts TCP 443 to Cloudflare IPs; Nginx enforces origin pull mTLS.
      allowedTCPPorts = [ 443 ];
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Access (SSH)
  # ------------------------------------------------------------------------------------------------
  hakula.access.ssh.authorizedKeys = [ keys.users.gcp ];

  # ------------------------------------------------------------------------------------------------
  # Deployment
  # ------------------------------------------------------------------------------------------------
  nix.settings.always-allow-substitutes = config.deployment.buildOnTarget;

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.backup = {
    enable = true;
    b2Bucket = "hakula-vaultwarden-backup";
    b2AccessKeyIdSecret = "us-2/backup/b2-access-key-id";
    b2SecretAccessKeySecret = "us-2/backup/b2-secret-access-key";
    resticPasswordSecret = "us-2/backup/restic-password";
    vaultwarden.enable = true;
  };
  hakula.services.beszel.agent.enable = true;
  hakula.services.nginx = {
    enable = true;
    acmeDnsTokenSecret = "us-2/cloudflare/dns-api-token";
  };
  hakula.services.openssh.enable = true;
  hakula.services.tailscale.enable = true;
  hakula.services.vaultwarden.enable = true;

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = "26.11";
}
