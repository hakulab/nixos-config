# ==================================================================================================
# Feishu CLI
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  corpHosts,
  secretPath,
  ...
}:

let
  cfg = config.hakula.feishu.cli;

  larkCli = pkgs.lark-cli.override {
    proxyHost = corpHosts.feishuProxy;
  };

  activateCliConfig = repoLib.mkNuCommand {
    inherit pkgs;
    name = "activate-feishu-cli-config";
    script = ./activate-cli-config.nu;
    runtimeInputs = [ pkgs.coreutils ];
    flags = {
      app-id-file = secretPath "feishu/cli/app-id";
      app-secret-file = secretPath "feishu/cli/app-secret";
      output-file = "${config.home.homeDirectory}/.lark-cli/config.json";
    };
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.feishu.cli = {
    enable = lib.mkEnableOption "corporate Feishu CLI";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    hakula.secrets.required = {
      "feishu/cli/app-id" = { };
      "feishu/cli/app-secret" = { };
    };

    # ----------------------------------------------------------------------------------------------
    # CLI
    # ----------------------------------------------------------------------------------------------
    home.packages = [ larkCli ];

    home.activation.feishuCliConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${lib.getExe activateCliConfig}
    '';
  };
}
