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

    # Password-only PAM service for `sudo -i` so SSH sessions inside a local GUI tmux server can
    # pre-authenticate on the CLI without triggering local GUI auth dialogs (Touch ID, Apple Watch).
    environment.etc."pam.d/sudo-i".text = ''
      auth       sufficient     pam_smartcard.so
      auth       required       pam_opendirectory.so
      account    required       pam_permit.so
      password   required       pam_deny.so
      session    required       pam_permit.so
    '';

    # Preserve SUDO_ASKPASS across nix-darwin's `sudo --user` Homebrew handoff for `sudo -A` cask
    # upgrades, point `pam_login_service` at `sudo-i` so `sudo -i` bypasses `sudo_local` GUI auth
    # dialogs in SSH-attached tmux sessions, and use global sudo timestamps because macOS defaults
    # to `use_pty` with `timestamp_type = tty`, preventing nested `sudo` hops during activation
    # from reusing the outer tty's cached timestamp.
    security.sudo.extraConfig = ''
      Defaults:root,%admin env_keep += "SUDO_ASKPASS"
      Defaults pam_login_service = sudo-i
      Defaults timestamp_type = global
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
