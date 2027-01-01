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
  # Storage
  # ------------------------------------------------------------------------------------------------
  disko.devices.disk.main.device = "/dev/nvme0n1";

  # ------------------------------------------------------------------------------------------------
  # Deployment
  # ------------------------------------------------------------------------------------------------
  hakula.nix.extraCaches = [ "niks3-private" ];

  nix.settings = {
    cores = 4;
    max-jobs = 4;
    min-free = lib.mkForce (20 * 1024 * 1024 * 1024);
    max-free = lib.mkForce (36 * 1024 * 1024 * 1024);
  };

  programs.nh.clean.extraArgs = lib.mkForce "--keep 3 --keep-since 2d";

  # ------------------------------------------------------------------------------------------------
  # Remote Builds
  # ------------------------------------------------------------------------------------------------
  environment.sessionVariables.SCCACHE_CACHE_SIZE = "4G";

  home-manager.users.${user.name} = {
    hakula.cpp.ccacheSettings.max_size = "4G";
    home.sessionVariables.SCCACHE_CACHE_SIZE = "4G";
  };

  systemd.tmpfiles.rules = [
    "d ${homeDir}/.cache/remote-builds 0700 ${user.name} ${user.group} cmBM:5d"
  ];

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services = {
    diskGuard.enable = true;
    idleShutdown.enable = true;
  };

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
