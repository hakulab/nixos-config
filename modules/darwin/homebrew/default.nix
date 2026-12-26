# ==================================================================================================
# Homebrew Packages
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  ...
}:

let
  esc = lib.escapeShellArg;

  # Homebrew bundle runs `mas outdated` and `mas uninstall` during activation, which can hang on
  # App Store dialogs or remove manually installed App Store and iOS compatibility apps. Let the
  # App Store manage updates and removals itself. Also fall back to `/Applications/<name>.app` for
  # bare `mas list` because `mas` relies on Spotlight indexing. When Spotlight omits
  # `/Applications`, `brew bundle` otherwise reinstalls every declared app and triggers Apple
  # Account redownload dialogs for cross-region purchases.
  masWrapper = repoLib.mkNuCommand {
    inherit pkgs;
    name = "mas";
    script = ./mas-wrapper.nu;
    config = {
      applicationsDir = "/Applications";
      apps = config.homebrew.masApps;
      masBin = lib.getExe pkgs.mas;
    };
  };

  masBinDir = lib.makeBinPath [ pkgs.mas ];
  rawBrewBundleCmd = config.homebrew.onActivation.brewBundleCmd { onlyCheck = false; };
  brewBundleCmd =
    builtins.replaceStrings [ masBinDir ] [ (lib.makeBinPath [ masWrapper ]) ]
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
    onActivation = {
      autoUpdate = true;
      cleanup = "uninstall";
      extraEnv = {
        DO_NOT_TRACK = "1";
        HOMEBREW_NO_ANALYTICS = "1";
        # Prevent Homebrew's utils/sudo.sh from running `sudo --reset-timestamp` before its first
        # `sudo` call, which would wipe the cached timestamp from activation.
        HOMEBREW_SUDO_CHECKED = "1";
        XDG_CONFIG_HOME = config.home-manager.users.${config.homebrew.user}.xdg.configHome;
      };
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
      "readdle-spark"
      "rectangle"
      "steam"
      "telegram"
      "tencent-lemon"
      "tencent-meeting"
      "token-monitor"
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
      "Keynote" = 361285480;
      "Numbers" = 361304891;
      "Pages" = 361309726;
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
