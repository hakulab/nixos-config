# ==================================================================================================
# Repository Library
# ==================================================================================================

{
  lib,
  devkit,
}:

let
  mkNuCommand = import ./nu-command { inherit lib devkit; };
  telemetry = import ./telemetry.nix { inherit lib; };
  proxy = import ./proxy { inherit lib telemetry; };
  systemd = import ./systemd.nix { inherit lib; };
  wrapPackage = import ./wrap-package.nix { inherit lib; };
in
{
  inherit
    mkNuCommand
    proxy
    systemd
    telemetry
    wrapPackage
    ;

  aria2 = import ./aria2.nix;
  backup = import ./backup.nix { inherit lib; };
  heartbeat = import ./heartbeat { inherit lib mkNuCommand systemd; };
  hosts = import ./hosts { inherit mkNuCommand; };
  mihomo = import ./mihomo { inherit lib mkNuCommand proxy; };
  nginx = import ./nginx { inherit lib; };
  packagesFor = pkgs: import ./packages.nix { inherit pkgs; };
  rclone = import ./rclone.nix { inherit lib; };
  secrets = import ./secrets.nix { inherit lib; };
  ssh = import ./ssh.nix { inherit lib; };
  tmux = import ./tmux;
  toolingFor = pkgs: import ./tooling.nix { inherit pkgs; };
  wsl = import ./wsl { inherit lib; };
}
