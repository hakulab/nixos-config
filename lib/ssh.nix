# ==================================================================================================
# SSH Configuration
# ==================================================================================================

{
  lib,
}:

let
  builderAlias = server: "${server.name}-builder";
  builders = lib.filter (server: server.isBuilder);
in
{
  # ------------------------------------------------------------------------------------------------
  # Distributed builders
  # ------------------------------------------------------------------------------------------------
  mkBuildMachines =
    servers: sshKey:
    map (server: {
      inherit sshKey;
      hostName = builderAlias server;
      system = "x86_64-linux";
      protocol = "ssh-ng";
      sshUser = "nix-ssh";
      maxJobs = server.maxJobs or 1;
      speedFactor = server.speedFactor or 1;
      supportedFeatures = server.supportedFeatures or [ ];
    }) (builders servers);

  mkBuilderExtraConfig =
    servers: tailscale:
    lib.concatMapStringsSep "\n" (server: ''
      Host ${builderAlias server}
        HostName ${server.name}
        Port ${toString server.port}
        User nix-ssh
        HostKeyAlias ${server.name}
        StrictHostKeyChecking yes
        UserKnownHostsFile /dev/null
        IdentitiesOnly yes
        IdentityAgent none
        BatchMode yes
        ProxyCommand ${tailscale} nc %h %p
    '') (builders servers);

  # ------------------------------------------------------------------------------------------------
  # SSH configuration helpers
  # ------------------------------------------------------------------------------------------------
  mkExtraConfig =
    servers:
    lib.concatMapStringsSep "\n" (server: ''
      Host ${server.name}
        HostName ${server.ip}
        Port ${toString server.port}
        User root
        ServerAliveInterval 60
    '') (lib.filter (server: !(server ? iap)) servers);

  mkKnownHosts =
    servers:
    lib.listToAttrs (
      map (server: {
        inherit (server) name;
        value = {
          extraHostNames = lib.optionals (!(server ? iap)) [
            server.displayName
            server.ip
            "[${server.ip}]:${toString server.port}"
          ];

          publicKey = server.hostKey;
        };
      }) servers
    );
}
