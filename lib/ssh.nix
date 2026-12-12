# ==================================================================================================
# SSH Configuration
# ==================================================================================================

{
  lib,
}:

{
  # ------------------------------------------------------------------------------------------------
  # Distributed builders
  # ------------------------------------------------------------------------------------------------
  mkBuildMachines =
    servers: sshKey:
    map (server: {
      inherit sshKey;
      hostName = server.name;
      system = "x86_64-linux";
      protocol = "ssh-ng";
      sshUser = "nix-ssh";
      maxJobs = server.maxJobs or 1;
      speedFactor = server.speedFactor or 1;
      supportedFeatures = server.supportedFeatures or [ ];
    }) (lib.filter (s: s.isBuilder) servers);

  # ------------------------------------------------------------------------------------------------
  # SSH configuration helpers
  # ------------------------------------------------------------------------------------------------
  mkExtraConfig =
    servers:
    lib.concatMapStringsSep "\n" (
      server:
      ''
        Host ${server.name}
          HostName ${server.ip}
          Port ${toString server.port}
          User root
          ServerAliveInterval 60
      ''
      + lib.optionalString server.isBuilder ''
        Match originalhost ${server.name} user nix-ssh
          StrictHostKeyChecking yes
          IdentitiesOnly yes
      ''
    ) (lib.filter (server: !(server ? iap)) servers);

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
