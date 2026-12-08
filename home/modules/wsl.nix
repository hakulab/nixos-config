# ==================================================================================================
# WSL Workstation Bundle
# ==================================================================================================

{
  config,
  lib,
  corpHosts,
  ...
}:

let
  inherit (corpHosts) wildcardDomain;

  cfg = config.hakula.wsl;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.wsl = {
    enable = lib.mkEnableOption "Hakula's WSL workstation Home Manager bundle";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Home Manager Overrides
    # ----------------------------------------------------------------------------------------------
    agents.proxy.noProxy = [ wildcardDomain ];

    hakula.cursor = {
      extensions.prune = lib.mkForce false;
      windowsSync.enable = lib.mkDefault true;
      mirroredNetworking.enable = lib.mkDefault true;
    };

    hakula.zed.windowsSync.enable = lib.mkDefault true;

    hakula.fonts.windowsSync.enable = lib.mkDefault true;
  };
}
