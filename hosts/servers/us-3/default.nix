# ==================================================================================================
# US-3 Host Configuration
# ==================================================================================================

{
  config,
  lib,
  repo,
  ...
}:

let
  inherit (config.hakula) user;
  homeDir = config.users.users.${user.name}.home;
in
{
  imports = [
    repo.profiles.platform.gce
    repo.profiles.role.server
  ];

  # ------------------------------------------------------------------------------------------------
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking.firewall.allowedTCPPorts = [ 443 ];

  # ------------------------------------------------------------------------------------------------
  # Deployment
  # ------------------------------------------------------------------------------------------------
  hakula.nix.extraCaches = [ "niks3-private" ];

  nix.settings = {
    min-free = lib.mkForce (12 * 1024 * 1024 * 1024);
    max-free = lib.mkForce (24 * 1024 * 1024 * 1024);
  };

  # ------------------------------------------------------------------------------------------------
  # Remote Builds
  # ------------------------------------------------------------------------------------------------
  home-manager.users.${user.name} = {
    hakula.cpp.ccacheSettings.max_size = "4G";
    home.sessionVariables.SCCACHE_CACHE_SIZE = "4G";
  };

  systemd.tmpfiles.rules = [
    "d ${homeDir}/.cache/remote-builds 0700 ${user.name} ${user.group} 7d"
  ];

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.nginx = {
    enable = true;
    acmeDnsTokenSecret = "us-3/cloudflare/dns-api-token";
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

  # ------------------------------------------------------------------------------------------------
  # Containers
  # ------------------------------------------------------------------------------------------------
  virtualisation.docker = {
    enable = true;
    autoPrune.enable = true;
  };

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = "26.11";
}
