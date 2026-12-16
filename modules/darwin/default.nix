# ==================================================================================================
# Darwin (macOS) Configuration
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  inputs,
  repoLib,
  domains,
  servers,
  ...
}:

let
  packages = repoLib.packagesFor pkgs;
  userName = config.hakula.user.name;
  userHome = "/Users/${userName}";

  sshCfg = config.hakula.access.ssh;
  serverList = lib.attrValues servers;
  hasBuilders = lib.any (server: server.isBuilder) serverList;
  builderKeyPath = config.sops.secrets.builder-ssh-key.path;

  updateTelemetryHosts = lib.getExe (
    repoLib.hosts.mkUpdateScript {
      inherit pkgs;
      name = "update-telemetry-hosts";
      owner = "telemetry";
      entries = repoLib.telemetry.hostsEntries domains.telemetry;
      group = "wheel";
    }
  );
in
{
  imports = [
    inputs.agents-nix.darwinModules.default

    ./homebrew.nix
    ./system.nix

    ./aria2
    ./beszel
    ./betterdisplay
    ./drivedx
    ./keka
    ./mihomo
    ./nh-clean
    ./ssh
    ./tailscale
    ./tunnel

    ../shared/base
    ../shared/nix-caches
    ../shared/tailscale
    ../shared/user
    ../shared/user-secrets
  ];

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = {
    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.age.sshKeyPaths = [ "${userHome}/.ssh/id_ed25519" ];

    sops.secrets.builder-ssh-key = lib.mkIf hasBuilders (
      repoLib.secrets.mkSecret {
        name = "builders/ssh-key";
      }
    );

    # ----------------------------------------------------------------------------------------------
    # Nix Configuration
    # ----------------------------------------------------------------------------------------------
    nix = {
      enable = true;
      distributedBuilds = hasBuilders;
      buildMachines = repoLib.ssh.mkBuildMachines serverList builderKeyPath;
      settings.builders-use-substitutes = lib.mkIf hasBuilders true;
    };

    # ----------------------------------------------------------------------------------------------
    # Environment
    # ----------------------------------------------------------------------------------------------
    launchd.user.envVariables.PATH = [
      "${userHome}/.nix-profile/bin"
      "/etc/profiles/per-user/${userName}/bin"
      "/run/current-system/sw/bin"
      "/nix/var/nix/profiles/default/bin"
      "/opt/homebrew/bin"
      "/opt/homebrew/sbin"
      "/usr/local/bin"
      "/usr/bin"
      "/bin"
      "/usr/sbin"
      "/sbin"
    ];

    # ----------------------------------------------------------------------------------------------
    # Users & Security
    # ----------------------------------------------------------------------------------------------
    hakula.user.group = "staff";

    users.users.${userName} = {
      name = userName;
      home = userHome;
      openssh.authorizedKeys.keys = sshCfg.authorizedKeys;
    };

    system.primaryUser = userName;

    # nix-darwin does not expose ignore_ssh on pam_reattach, so SSH triggers GUI auth dialogs.
    security.pam.services.sudo_local.text = ''
      auth       optional       ${pkgs.pam-reattach}/lib/pam/pam_reattach.so ignore_ssh
      auth       sufficient     pam_tid.so
    '';

    # Preserve SUDO_ASKPASS across sudo elevation and nix-darwin's `sudo --user` Homebrew
    # bundle handoff so non-interactive cask upgrades can elevate via `sudo -A`.
    security.sudo.extraConfig = ''
      Defaults:root,%admin env_keep += "SUDO_ASKPASS"
    '';

    # ----------------------------------------------------------------------------------------------
    # Networking
    # ----------------------------------------------------------------------------------------------
    # Network → Firewall
    networking.applicationFirewall = {
      enable = true;
      enableStealthMode = true;
      # Built-in signed macOS daemons (such as Continuity and iPhone Mirroring) require this.
      allowSigned = true;
      allowSignedApp = false;
    };

    system.activationScripts.postActivation.text = lib.mkAfter "${updateTelemetryHosts}\n";

    # ----------------------------------------------------------------------------------------------
    # SSH Configuration (system-wide)
    # ----------------------------------------------------------------------------------------------
    programs.ssh = {
      extraConfig =
        repoLib.ssh.mkBuilderExtraConfig serverList (
          lib.getExe' config.services.tailscale.package "tailscale"
        )
        + repoLib.ssh.mkExtraConfig serverList;
      knownHosts = repoLib.ssh.mkKnownHosts serverList;
    };

    # ----------------------------------------------------------------------------------------------
    # Shell & Environment
    # ----------------------------------------------------------------------------------------------
    environment.shells = [
      pkgs.zsh
    ];

    # ----------------------------------------------------------------------------------------------
    # Fonts & Packages
    # ----------------------------------------------------------------------------------------------
    fonts.packages = packages.fonts;
    environment.systemPackages = [
      pkgs.thaw
    ];

    # ----------------------------------------------------------------------------------------------
    # LLM Assistants
    # ----------------------------------------------------------------------------------------------
    agents = {
      computerUse.enable = true;
      desktopApps = {
        antigravity.enable = true;
        chatgpt.enable = true;
        grokBuild.enable = true;
      };
    };
  };
}
