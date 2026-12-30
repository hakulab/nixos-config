# ==================================================================================================
# US-2 Host Configuration
# ==================================================================================================

{
  lib,
  repo,
  ...
}:

{
  imports = [
    repo.profiles.platform.gce
    repo.profiles.role.server
  ];

  # ------------------------------------------------------------------------------------------------
  # Memory
  # ------------------------------------------------------------------------------------------------
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
  };

  # ------------------------------------------------------------------------------------------------
  # Deployment
  # ------------------------------------------------------------------------------------------------
  nix.settings = {
    max-jobs = 0;
    # Cap the download buffer below the 1 GiB default so deployments do not OOM on 1 GiB RAM.
    download-buffer-size = lib.mkForce (64 * 1024 * 1024);
  };

  # ------------------------------------------------------------------------------------------------
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking.firewall.allowedTCPPorts = [ 443 ];

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.backup = {
    enable = true;
    b2Bucket = "hakula-vaultwarden-backup";
    b2AccessKeyIdSecret = "us-2/backup/b2-access-key-id";
    b2SecretAccessKeySecret = "us-2/backup/b2-secret-access-key";
    resticPasswordSecret = "us-2/backup/restic-password";
    beszel.enable = true;
    healthchecks.enable = true;
    vaultwarden.enable = true;
  };

  hakula.services.beszel.hub.enable = true;
  hakula.services.healthchecks.enable = true;

  hakula.services.nginx = {
    enable = true;
    acmeDnsTokenSecret = "us-2/cloudflare/dns-api-token";
  };

  hakula.services.vaultwarden.enable = true;

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = "26.11";
}
