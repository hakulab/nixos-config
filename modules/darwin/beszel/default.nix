# ==================================================================================================
# Beszel (Monitoring Agent)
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

  cfg = config.hakula.services.beszel.agent;
  userName = config.hakula.user.name;
  userGroup = config.hakula.user.group;

  dataDir = "/var/lib/beszel-agent";
  logDir = "/var/log/beszel-agent";
  hubUrlPath = config.sops.secrets.beszel-hub-url.path;
  hubKeyPath = config.sops.secrets.beszel-hub-key.path;
  agentTokenPath = config.sops.secrets.beszel-agent-token.path;

  startScript = pkgs.writeShellScript "beszel-agent-start" ''
    set -euo pipefail

    [[ -r ${esc hubUrlPath} && -s ${esc hubUrlPath} ]]
    [[ -r ${esc hubKeyPath} && -s ${esc hubKeyPath} ]]
    [[ -r ${esc agentTokenPath} && -s ${esc agentTokenPath} ]]

    HUB_URL=$(< ${esc hubUrlPath})
    export HUB_URL

    exec ${lib.getExe' pkgs.beszel "beszel-agent"}
  '';
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.beszel = {
    agent.enable = lib.mkEnableOption "Beszel monitoring agent";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.hakula.services.tailscale.enable;
        message = "Beszel agent requires Tailscale. Enable it via hakula.services.tailscale.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Directory management
    # ----------------------------------------------------------------------------------------------
    system.activationScripts.preActivation.text = lib.mkAfter ''
      install -dm0755 /var/lib
      install -dm0700 \
        -o ${esc userName} \
        -g ${esc userGroup} \
        ${esc dataDir}
      install -dm0750 \
        -o ${esc userName} \
        -g ${esc userGroup} \
        ${esc logDir}
    '';

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets.beszel-agent-token = repoLib.secrets.mkSecret {
      name = "beszel/agent-token";
      owner = userName;
      group = userGroup;
    };

    sops.secrets.beszel-hub-key = repoLib.secrets.mkSecret {
      name = "beszel/hub-key";
      owner = userName;
      group = userGroup;
    };

    sops.secrets.beszel-hub-url = repoLib.secrets.mkSecret {
      name = "beszel/hub-url";
      owner = userName;
      group = userGroup;
    };

    # ----------------------------------------------------------------------------------------------
    # Launchd daemon
    # ----------------------------------------------------------------------------------------------
    launchd.daemons.beszel-agent = {
      command = "${startScript}";

      serviceConfig = {
        UserName = userName;
        GroupName = userGroup;
        RunAtLoad = true;
        KeepAlive = true;
        ProcessType = "Background";
        ThrottleInterval = 30;
        Umask = 63;
        StandardOutPath = "${logDir}/beszel-agent.log";
        StandardErrorPath = "${logDir}/beszel-agent.log";

        EnvironmentVariables = {
          ALL_PROXY = "socks5h://127.0.0.1:${toString config.hakula.services.tailscale.socksPort}";
          DATA_DIR = dataDir;
          DISABLE_SSH = "true";
          GPU_COLLECTOR = "macmon";
          KEY_FILE = hubKeyPath;
          PATH = "${lib.makeBinPath [ pkgs.macmon ]}:/usr/bin:/bin:/usr/sbin:/sbin";
          SYSTEM_NAME = config.networking.hostName;
          TOKEN_FILE = agentTokenPath;
        };
      };
    };
  };
}
