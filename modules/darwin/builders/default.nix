# ==================================================================================================
# Darwin Remote Builders
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  servers,
  ...
}:

let
  serverList = lib.attrValues servers;
  hasBuilders = lib.any (server: server.isBuilder) serverList;
  builderKeyPath = config.sops.secrets.builder-ssh-key.path;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = {
    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets.builder-ssh-key = lib.mkIf hasBuilders (
      repoLib.secrets.mkSecret {
        name = "builders/ssh-key";
      }
    );

    # ----------------------------------------------------------------------------------------------
    # Nix Builders
    # ----------------------------------------------------------------------------------------------
    nix = {
      distributedBuilds = hasBuilders;
      buildMachines = repoLib.ssh.mkBuildMachines serverList builderKeyPath;
      settings.builders-use-substitutes = lib.mkIf hasBuilders true;
    };

    # ----------------------------------------------------------------------------------------------
    # SSH Client
    # ----------------------------------------------------------------------------------------------
    programs.ssh = {
      extraConfig =
        repoLib.ssh.mkBuilderExtraConfig serverList (
          lib.getExe' config.services.tailscale.package "tailscale"
        )
        + repoLib.ssh.mkExtraConfig serverList;
      knownHosts = repoLib.ssh.mkKnownHosts serverList;
    };
  };
}
