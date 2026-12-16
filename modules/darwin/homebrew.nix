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
  masBinDir = lib.makeBinPath [ pkgs.mas ];
  rawBrewBundleCmd = config.homebrew.onActivation.brewBundleCmd { onlyCheck = false; };
  brewBundleCmd =
    builtins.replaceStrings [ masBinDir ] [ (lib.makeBinPath [ masInstallOnly ]) ]
      rawBrewBundleCmd;
in
{
  assertions = [
    {
      assertion = lib.hasInfix (builtins.unsafeDiscardStringContext masBinDir) (
        builtins.unsafeDiscardStringContext rawBrewBundleCmd
      );
      message = "homebrew.onActivation.brewBundleCmd must include pkgs.mas in PATH for the mas wrapper override.";
    }
  ];

  # ------------------------------------------------------------------------------------------------
  # Homebrew configuration
  # ------------------------------------------------------------------------------------------------
  homebrew = {
    enable = true;

    # ----------------------------------------------------------------------------------------------
    # Activation policy
    # ----------------------------------------------------------------------------------------------
    # Keep system activation fast and non-blocking: `brew bundle` runs under `sudo --user`, where
    # upgrading casks with privileged installers or running GUI apps can block on `sudo` prompts
    # and stall Home Manager activation. Handle updates explicitly via `brew upgrade` or Latest.
    onActivation = {
      autoUpdate = false;
      cleanup = "uninstall";
      extraEnv = {
        DO_NOT_TRACK = "1";
        HOMEBREW_NO_ANALYTICS = "1";
        XDG_CONFIG_HOME = config.home-manager.users.${config.homebrew.user}.xdg.configHome;
      };
      upgrade = false;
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
      ${brewBundleCmd}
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
