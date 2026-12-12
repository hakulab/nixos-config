# ==================================================================================================
# Vaultwarden (Password Manager)
# ==================================================================================================

{
  config,
  lib,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.vaultwarden;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.vaultwarden = {
    enable = lib.mkEnableOption "Vaultwarden password manager";

    domain = lib.mkOption {
      type = lib.types.str;
      default = "vault.hakula.xyz";
      description = "Hostname for Vaultwarden (served over Nginx on port 443, Tailscale-only)";
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 8222;
      description = "Localhost port for Vaultwarden";
    };

    signupsAllowed = lib.mkEnableOption "Vaultwarden account signups";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.hakula.services.nginx.enable;
        message = "Vaultwarden requires Nginx. Enable it via hakula.services.nginx.enable = true.";
      }
      {
        assertion = config.hakula.services.tailscale.enable;
        message =
          "Vaultwarden requires Tailscale. " + "Enable it via hakula.services.tailscale.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Vaultwarden service
    # ----------------------------------------------------------------------------------------------
    services.vaultwarden = {
      enable = true;
      dbBackend = "sqlite";
      config = {
        DOMAIN = "https://${cfg.domain}";
        ROCKET_ADDRESS = "127.0.0.1";
        ROCKET_PORT = cfg.port;
        SIGNUPS_ALLOWED = cfg.signupsAllowed;
        INVITATIONS_ALLOWED = false;
        SHOW_PASSWORD_HINT = false;
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd service
    # ----------------------------------------------------------------------------------------------
    systemd.services.vaultwarden = repoLib.systemd.restartUnit;
  };
}
