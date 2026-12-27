# ==================================================================================================
# NixOS Modules
# ==================================================================================================

{
  imports = [
    ./aria2
    ./backup
    ./base
    ./beszel
    ./builders
    ./clash
    ./cloudreve
    ./earlyoom
    ./fhs-compat
    ./mihomo
    ./network
    ./nginx
    ./niks3
    ./nix-daemon-proxy
    ./nix-gc
    ./nix-ld
    ./peertube
    ./podman
    ./postgresql
    ./ssh
    ./tailscale
    ./umami
    ./vaultwarden
    ./wakapi
    ./xray

    ../shared
  ];
}
