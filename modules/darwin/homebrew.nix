# ==================================================================================================
# Homebrew Packages
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  ...
}:

let
  esc = lib.escapeShellArg;

  # Homebrew bundle runs `mas outdated` and `mas uninstall` during activation, which can hang on
  # App Store dialogs or remove manually installed App Store and iOS compatibility apps. Let the
  # App Store manage updates and removals itself.
  masInstallOnly = pkgs.writeShellScriptBin "mas" ''
    case "''${1-}" in
      outdated | uninstall)
        exit 0
        ;;
    esac
    exec ${lib.getExe pkgs.mas} "$@"
  '';
in
{
  # ------------------------------------------------------------------------------------------------
  # Homebrew configuration
  # ------------------------------------------------------------------------------------------------
  homebrew = {
    enable = true;

    # ----------------------------------------------------------------------------------------------
    # Activation policy
    # ----------------------------------------------------------------------------------------------
    onActivation = {
      autoUpdate = true;
      cleanup = "uninstall";
      extraEnv = {
        DO_NOT_TRACK = "1";
        HOMEBREW_NO_ANALYTICS = "1";
        XDG_CONFIG_HOME = config.home-manager.users.${config.homebrew.user}.xdg.configHome;
      };
      extraFlags = [ "--force-cleanup" ];
      upgrade = true;
    };

    # ----------------------------------------------------------------------------------------------
    # Packages
    # ----------------------------------------------------------------------------------------------
    taps = [
      "whatpulse/whatpulse"
    ];
    brews = [ ];
    casks = [
      "altserver"
      "docker-desktop"
      "free-download-manager"
      "google-chrome"
      "karabiner-elements"
      "keyclu"
      "latest"
      "mongodb-compass"
      "mos"
      "notion"
      "obs"
      "onedrive"
      "qq"
      "rectangle"
      "steam"
      "telegram"
      "tencent-lemon"
      "tencent-meeting"
      "tor-browser"
      "warp"
      "wetype"
      "whatpulse/whatpulse/whatpulse_chmodbpf"
      "whatpulse/whatpulse/whatpulse"
      "zed"
    ];

    # ----------------------------------------------------------------------------------------------
    # App Store apps
    # ----------------------------------------------------------------------------------------------
    masApps = {
      "AdGuard for Safari" = 1440147259;
      "Bitwarden" = 1352778147;
      "Dark Reader for Safari" = 1438243180;
      "Keynote" = 409183694;
      "Numbers" = 409203825;
      "Pages" = 409201541;
      "Userscripts" = 1463298887;
      "WeChat" = 836500024;
      "Windows App" = 1295203466;
      "Xcode" = 497799835;
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Activation
  # ------------------------------------------------------------------------------------------------
  system.activationScripts.homebrew.text = lib.mkForce ''
    run_homebrew_bundle() {
      PATH=${esc "${config.homebrew.prefix}/bin:${lib.makeBinPath [ masInstallOnly ]}"}:"$PATH" \
        sudo \
          --preserve-env=PATH \
          --user=${esc config.homebrew.user} \
          --set-home \
          env ${config.homebrew.onActivation.brewBundleCmd}
    }

    echo >&2 "Homebrew bundle..."
    if [ -f ${esc "${config.homebrew.prefix}/bin/brew"} ]; then
      if ! run_homebrew_bundle; then
        printf >&2 '%s\n' \
          'warning: Homebrew bundle failed. Continuing system activation with incomplete Homebrew package changes.'
      fi
    else
      printf >&2 '%s\n' \
        'warning: Homebrew is not installed. Skipping Homebrew package changes.'
    fi
  '';
}
