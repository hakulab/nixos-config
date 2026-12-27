# ==================================================================================================
# Server Baseline Profile
# ==================================================================================================

{
  config,
  lib,
  hostName,
  ...
}:

{
  # ------------------------------------------------------------------------------------------------
  # Deployment
  # ------------------------------------------------------------------------------------------------
  # Building on the target would otherwise rebuild every `allowSubstitutes = false` derivation
  # there, fetching its build inputs, even when CI already pushed the output.
  nix.settings.always-allow-substitutes = lib.mkDefault config.deployment.buildOnTarget;

  # ------------------------------------------------------------------------------------------------
  # Networking
  # ------------------------------------------------------------------------------------------------
  networking = {
    hostName = lib.mkDefault hostName;
    domain = lib.mkDefault "hakula.xyz";

    firewall = {
      enable = lib.mkDefault true;
      allowPing = lib.mkDefault true;
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Services
  # ------------------------------------------------------------------------------------------------
  hakula.services.beszel.agent.enable = lib.mkDefault true;
  hakula.services.earlyoom.enable = lib.mkDefault true;
  hakula.services.openssh.enable = lib.mkDefault true;
  hakula.services.tailscale.enable = lib.mkDefault true;
}
