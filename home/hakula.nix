# ==================================================================================================
# Hakula's Home Manager Configuration
# ==================================================================================================

{
  pkgs,
  lib,
  inputs,
  isDesktop,
  username,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isDarwin;

  homeDir =
    if isDarwin then
      "/Users/${username}"
    else if username == "root" then
      "/root"
    else
      "/home/${username}";
in
{
  imports = [
    inputs.flake-catalog.homeManagerModules.listenbrainz-scrobbler

    ./modules/shared.nix
    ./modules/darwin.nix
    ./modules/wsl.nix
    ./modules/stale-links.nix
    ./modules/corp-mirrors
    ./modules/cpp
    ./modules/editor
    ./modules/feishu
    ./modules/fonts
    ./modules/git
    ./modules/go
    ./modules/llm-assistants
    ./modules/mail-archive
    ./modules/nix
    ./modules/nodejs
    ./modules/python
    ./modules/rclone
    ./modules/rust
    ./modules/secrets
    ./modules/ssh
    ./modules/terminal
    ./modules/wakatime
  ];

  # ------------------------------------------------------------------------------------------------
  # Home Manager Settings
  # ------------------------------------------------------------------------------------------------
  home = {
    inherit username;
    homeDirectory = lib.mkDefault homeDir;
    stateVersion = lib.mkDefault "25.11";
  };

  # ------------------------------------------------------------------------------------------------
  # XDG Base Directories
  # ------------------------------------------------------------------------------------------------
  xdg.enable = true;

  # ------------------------------------------------------------------------------------------------
  # Home Manager Self-Management
  # ------------------------------------------------------------------------------------------------
  programs.home-manager.enable = true;

  # ------------------------------------------------------------------------------------------------
  # Assistant Tooling
  # ------------------------------------------------------------------------------------------------
  agents.t3code = {
    headless = lib.mkDefault (!isDesktop);
    service.launchdLabel = lib.mkDefault "com.hakula.t3code";
  };

  # ------------------------------------------------------------------------------------------------
  # Custom Modules
  # ------------------------------------------------------------------------------------------------
  hakula.cursor = {
    enable = true;
    extensions = {
      enable = isDesktop;
      prune = true;
    };
  };

  hakula.zed.enable = true;

  hakula.nix.configPath = lib.mkDefault "${homeDir}/gitlab/nixos-config";
}
