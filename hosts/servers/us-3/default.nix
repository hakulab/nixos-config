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
  # Deployment
  # ------------------------------------------------------------------------------------------------
  hakula.nix.extraCaches = [ "niks3-private" ];
  hakula.services.idleShutdown.enable = true;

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
