# ==================================================================================================
# SSH Configuration
# ==================================================================================================

{
  config,
  lib,
  servers,
  ssh,
  ...
}:

let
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

      "Hakula-Work" = {
        HostName = "wsl";
        User = "hakula";
        Port = ssh.port;
        IdentityFile = "${homeDir}/.ssh/id_ed25519";
        ProxyCommand = "tailscale nc %h %p";
        ForwardAgent = true;
      };
    }
    // serverSettings;
  };
}
