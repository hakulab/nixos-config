# ==================================================================================================
# GCE Platform Profile
# ==================================================================================================

{
  modulesPath,
  config,
  lib,
  keys,
  repo,
  hostName,
  ...
}:

{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    repo.modules.nixos
    ./disk-config.nix
  ];

  # ------------------------------------------------------------------------------------------------
  # Boot Loader & Hardware
  # ------------------------------------------------------------------------------------------------
  boot.loader = {
    efi.canTouchEfiVariables = false;
    grub = {
      enable = true;
      device = "nodev";
      efiSupport = true;
      efiInstallAsRemovable = true;
      configurationLimit = 5;

      extraConfig = ''
        serial --speed=115200 --unit=0 --word=8 --parity=no --stop=1
        terminal_input console serial
        terminal_output console serial
      '';
    };
  };

  boot.kernelParams = [ "console=ttyS0,115200n8" ];

  swapDevices = [
    {
      device = "/var/lib/swapfile";
      size = 4096;
    }
  ];

  # ------------------------------------------------------------------------------------------------
  # Storage
  # ------------------------------------------------------------------------------------------------
  disko.devices.disk.main.device =
    lib.mkDefault "/dev/disk/by-id/scsi-0Google_PersistentDisk_${hostName}";

  # ------------------------------------------------------------------------------------------------
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking = {
    inherit hostName;
    domain = lib.mkDefault "hakula.xyz";
    useDHCP = false;
    firewall.enable = lib.mkDefault true;
  };

  systemd.network = {
    enable = true;
    networks."10-wan" = {
      matchConfig.Driver = "virtio_net";
      networkConfig.DHCP = "ipv4";
      dhcpV4Config.UseMTU = true;
      linkConfig.RequiredForOnline = "routable";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Access (SSH)
  # ------------------------------------------------------------------------------------------------
  hakula.access.ssh.authorizedKeys = lib.mkDefault [ keys.users.gcp ];

  # ------------------------------------------------------------------------------------------------
  # Deployment
  # ------------------------------------------------------------------------------------------------
  nix.settings.always-allow-substitutes = lib.mkDefault config.deployment.buildOnTarget;

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.beszel.agent.enable = lib.mkDefault true;
  hakula.services.earlyoom.enable = lib.mkDefault true;
  hakula.services.openssh.enable = lib.mkDefault true;
  hakula.services.tailscale.enable = lib.mkDefault true;

  # ------------------------------------------------------------------------------------------------
  # System State
  # ------------------------------------------------------------------------------------------------
  system.stateVersion = lib.mkDefault "26.11";
}
