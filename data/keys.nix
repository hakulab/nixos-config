# ==================================================================================================
# SSH Public Keys
# ==================================================================================================

# cspell:ignoreRegExp /(?<= = "ssh-ed25519 )[A-Za-z0-9+/]{68}(?= )/g

{
  # MacBook Nix daemon's builder key
  builder = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOF5buKC24bpB1HlmtkEOG0nOlyF4shhpEewz5DCrvr0 builder";

  # User SSH keys (~/.ssh/<provider>/id_ed25519.pub)
  users = {
    cloudcone = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPqd9HS6uF0h0mXMbIwCv9yrkvvdl3o1wUgQWVkjKuiJ cloudcone";
    dmit = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDniOpCdWc/0ne5my9fUKmxkWH7IrAGALzbdc6T83rQi dmit";
    gcp = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBfyS4RgCopvUiEGeptNNrovOvl+RPrEsF7ORiX/8zO6 gcp";
  };

  # Server SSH host keys (/etc/ssh/ssh_host_ed25519_key.pub)
  hosts = {
    tw-1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMpQwpzM+hdVXaqlhYEiuWm7Grn9Rcy73WD4fsjUW4O0";
    us-1 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIM7sPLIoCS4frp1la++4Iv2ws/3L0dRcRSnD5CNCP5s3";
    us-2 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIP6au3iNk3Wi43Ap7Peynh9S+2t62seCaD1B01m1vYnG";
    us-3 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKm18dKxoTNMPHDrxgTskuVFHUENkRiETjqSH5Aihup4";
    us-4 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDJCY6UGyWXNDi+JXSXzsiVLOqMOQRnyfF3ZGRR9lGq4";
    devvm = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMgylLKYgQj+SAzLNQSsJYWv4dabX33FmvvG/C2GcUxZ";
  };

  # Workstation SSH keys (~/.ssh/id_ed25519.pub)
  workstations = {
    macbook = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIK+FcR3wQnWYQm7Jhk5J+D9xBUj81Yv7HLRumCHg5ffn";
    wsl = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIWfYOT8WdYxjgxLzxqVnCAlOweMjHKKQw3vgjsAvSCg";
  };
}
