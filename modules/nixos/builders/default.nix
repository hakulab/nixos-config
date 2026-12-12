# ==================================================================================================
# NixOS Remote Builder
# ==================================================================================================

{
  lib,
  hostName,
  keys,
  repoLib,
  servers,
  ...
}:

let
  remoteServers = lib.filter (s: s.name != hostName) (lib.attrValues servers);
in
{
  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf (builtins.hasAttr hostName servers) {
    # ----------------------------------------------------------------------------------------------
    # Nix SSH Server
    # ----------------------------------------------------------------------------------------------
    nix.sshServe = lib.mkIf servers.${hostName}.isBuilder {
      enable = true;
      protocol = "ssh-ng";
      trusted = true;
      keys = [ "from=\"100.64.0.0/10,fd7a:115c:a1e0::/48\",restrict ${keys.builder}" ];
    };

    # ----------------------------------------------------------------------------------------------
    # SSH Client
    # ----------------------------------------------------------------------------------------------
    programs.ssh = {
      extraConfig = repoLib.ssh.mkExtraConfig remoteServers;
      knownHosts = repoLib.ssh.mkKnownHosts remoteServers;
    };
  };
}
