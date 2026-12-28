# ==================================================================================================
# Darwin (macOS) Modules
# ==================================================================================================

{
  inputs,
  ...
}:

{
  imports = [
    inputs.agents-nix.darwinModules.default

    ./system.nix

    ./aria2
    ./backup
    ./base
    ./beszel
    ./betterdisplay
    ./builders
    ./drivedx
    ./exclusions
    ./homebrew
    ./keka
    ./mihomo
    ./nh-clean
    ./ssh
    ./tailscale
    ./tunnel

    ../shared
  ];
}
