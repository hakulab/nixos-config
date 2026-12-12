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
  config = lib.mkIf (builtins.hasAttr hostName servers) {
    nix.sshServe = lib.mkIf servers.${hostName}.isBuilder {
      enable = true;
      protocol = "ssh-ng";
      trusted = true;
      keys = [ "restrict ${keys.builder}" ];
    };

    programs.ssh = {
      extraConfig = repoLib.ssh.mkExtraConfig remoteServers;
      knownHosts = repoLib.ssh.mkKnownHosts remoteServers;
    };
  };
}
