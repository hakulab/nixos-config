# ==================================================================================================
# SSH Configuration
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  servers,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isLinux;

  homeDir = config.home.homeDirectory;

  serverSettings = lib.concatMapAttrs (
    _: server:
    let
      admin = {
        HostName = server.name;
        User = "hakula";
        Port = server.port;
        IdentityFile = "${homeDir}/.ssh/${server.provider}/id_ed25519";
        IdentitiesOnly = true;
        HostKeyAlias = server.name;
        StrictHostKeyChecking = true;
        GlobalKnownHostsFile = builtins.toFile "${server.name}-known-hosts" ''
          ${server.name} ${server.hostKey}
        '';
        UserKnownHostsFile = "/dev/null";
      };

      recovery = admin // {
        ControlPath = "none";
      };
    in
    {
      ${server.displayName} = admin // {
        ProxyCommand = "tailscale nc %h %p";
      };
    }
    // lib.optionalAttrs (server ? ip) {
      "${server.displayName}-Direct" = recovery // {
        HostName = server.ip;
        ProxyCommand = "none";
      };
    }
    // lib.optionalAttrs (server ? iap) {
      "${server.displayName}-IAP" = recovery // {
        ProxyCommand =
          "nix shell 'nixpkgs#google-cloud-sdk' -c gcloud compute start-iap-tunnel %h %p "
          + lib.escapeShellArgs [
            "--listen-on-stdin"
            "--zone=${server.iap.zone}"
            "--project=${server.iap.project}"
            "--verbosity=error"
          ];
      };
    }
  ) servers;
in
{
  # ------------------------------------------------------------------------------------------------
  # SSH Client
  # ------------------------------------------------------------------------------------------------
  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    settings = {
      "*" = {
        ControlMaster = "auto";
        ControlPath = "~/.ssh/cm-%C";
        ControlPersist = "10m";
        ServerAliveInterval = 15;
        ServerAliveCountMax = 3;
      };

      "github.com-hakula139" = {
        HostName = "github.com";
        User = "git";
        IdentityFile = "${homeDir}/.ssh/GitHub/hakula139";
        # %C hashes HostName, so isolate this alias from the default github.com socket.
        ControlPath = "none";
      };

      "Hakula-MacBook" = {
        HostName = "hakula-macbook";
        User = "hakula";
        Port = 22;
        IdentityFile = "${homeDir}/.ssh/id_ed25519";
        ProxyCommand = "tailscale nc %h %p";
        ForwardAgent = true;
      };
    }
    // serverSettings;
  };

  # ------------------------------------------------------------------------------------------------
  # SSH Agent
  # ------------------------------------------------------------------------------------------------
  services.ssh-agent.enable = lib.mkIf isLinux true;

  systemd.user.services = lib.mkIf config.services.ssh-agent.enable {
    ssh-agent.Service = repoLib.systemd.restart // {
      # ssh-agent will not bind over a socket a killed agent leaves behind.
      ExecStartPre = "${lib.getExe' pkgs.coreutils "rm"} -f %t/${config.services.ssh-agent.socket}";
    };
  };
}
