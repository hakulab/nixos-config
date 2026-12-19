# ==================================================================================================
# GCE Hardware Profile
# ==================================================================================================

{
  modulesPath,
  repo,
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
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking.useDHCP = false;

  systemd.network = {
    enable = true;
    networks."10-wan" = {
      matchConfig.Driver = "virtio_net";
      networkConfig.DHCP = "ipv4";
      dhcpV4Config.UseMTU = true;
      linkConfig.RequiredForOnline = "routable";
    };
  };
}
