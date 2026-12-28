# ==================================================================================================
# Feishu CalDAV Calendar Sync
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  secretPath,
  ...
}:

let
  cfg = config.hakula.feishu.caldav;

  readCaldav = key: [
    (lib.getExe' pkgs.coreutils "cat")
    (secretPath "feishu/caldav/${key}")
  ];
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.feishu.caldav = {
    enable = lib.mkEnableOption "Feishu CalDAV calendar sync with vdirsyncer and khal";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    hakula.secrets.required = {
      "feishu/caldav/password" = { };
      "feishu/caldav/url" = { };
      "feishu/caldav/username" = { };
    };

    # ----------------------------------------------------------------------------------------------
    # Calendar
    # ----------------------------------------------------------------------------------------------
    accounts.calendar = {
      basePath = "${config.xdg.dataHome}/calendars";
      accounts.feishu = {
        remote = {
          type = "caldav";
          passwordCommand = readCaldav "password";
        };

        local = {
          type = "filesystem";
          fileExt = ".ics";
        };

        vdirsyncer = {
          enable = true;
          urlCommand = readCaldav "url";
          userNameCommand = readCaldav "username";
          conflictResolution = "remote wins";
          timeRange = {
            start = "datetime.now() - timedelta(days=14)";
            end = "datetime.now() + timedelta(days=1)";
          };
        };

        khal = {
          enable = true;
          readOnly = true;
        };
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Programs
    # ----------------------------------------------------------------------------------------------
    programs.vdirsyncer.enable = true;

    programs.khal = {
      enable = true;
      locale = {
        dateformat = "%Y-%m-%d";
        datetimeformat = "%Y-%m-%dT%H:%M:%S%z";
        longdateformat = "%Y-%m-%d";
        longdatetimeformat = "%Y-%m-%dT%H:%M:%S%z";
        timeformat = "%H:%M";
      };
    };
  };
}
