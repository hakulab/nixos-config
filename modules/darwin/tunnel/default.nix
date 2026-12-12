# ==================================================================================================
# Network Tunnel
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  corpHosts,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.tunnel;
  esc = lib.escapeShellArg;

  userName = config.hakula.user.name;
  homeDir = config.users.users.${userName}.home;

  gatewayHost = corpHosts.llmGateway;
  localPort = 8443;

  upFlag = "/var/run/tunnel.up";

  updateTunnelHosts = lib.getExe (
    repoLib.hosts.mkUpdateScript {
      inherit pkgs;
      name = "update-tunnel-hosts";
      owner = "tunnel";
      entries = lib.optionals cfg.enable [
        "127.0.0.1 ${gatewayHost}"
      ];
      group = "wheel";
    }
  );

  controlPackage = repoLib.mkNuCommand {
    inherit pkgs;
    name = "tunnel";
    script = ./control.nu;

    runtimeInputs = [
      pkgs.coreutils
      config.services.tailscale.package
    ];

    flags = {
      user-name = userName;
      up-flag = upFlag;
    };
  };

  relayCommand = [
    (lib.getExe pkgs.socat)
    "TCP-LISTEN:443,bind=127.0.0.1,reuseaddr,fork"
    "TCP:127.0.0.1:${toString localPort}"
  ];

  sshOptions = {
    BatchMode = "yes";
    ConnectTimeout = 10;
    # Keep launchd as the sole lifecycle owner because ControlPersist exits 0 after detaching.
    ControlMaster = "no";
    ControlPath = "none";
    ControlPersist = "no";
    ExitOnForwardFailure = "yes";
    ForwardAgent = "no";
    ServerAliveCountMax = 3;
    ServerAliveInterval = 30;
  };

  tunnelCommand = [
    (lib.getExe' pkgs.openssh "ssh")

    "-N"

    "-L"
    "127.0.0.1:${toString localPort}:${gatewayHost}:443"
  ]
  ++ lib.concatLists (
    lib.mapAttrsToList (name: value: [
      "-o"
      "${name}=${toString value}"
    ]) sshOptions
  );

  # The gate exits 0, which ends launchd's restarts after tunnel down.
  upFlagGate = "[ -s ${esc upFlag} ] || exit 0";

  tunnelScript = pkgs.writeShellScript "tunnel" ''
    set -euo pipefail

    ${upFlagGate}
    host=$(<${esc upFlag})
    exec ${lib.escapeShellArgs tunnelCommand} -- "$host"
  '';
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.tunnel = {
    enable = lib.mkEnableOption "LLM gateway tunnel through Tailscale";
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkMerge [
    # Rewrite unconditionally: disabling the module must stop resolving the gateway to a loopback
    # port that no longer forwards.
    {
      # --------------------------------------------------------------------------------------------
      # Hosts file
      # --------------------------------------------------------------------------------------------
      system.activationScripts.postActivation.text = lib.mkAfter "${updateTunnelHosts}\n";
    }

    (lib.mkIf cfg.enable {
      # --------------------------------------------------------------------------------------------
      # Packages
      # --------------------------------------------------------------------------------------------
      environment.systemPackages = [
        controlPackage
      ];

      # --------------------------------------------------------------------------------------------
      # Launchd daemons (macOS)
      # --------------------------------------------------------------------------------------------
      launchd.daemons.tunnel.serviceConfig = {
        # The system shell can check the flag before the Nix store is mounted.
        ProgramArguments = [
          "/bin/sh"
          "-c"
          ''
            ${upFlagGate}
            exec ${lib.escapeShellArgs relayCommand}
          ''
        ];

        RunAtLoad = true;
        KeepAlive.SuccessfulExit = false;
        ProcessType = "Standard";
        ThrottleInterval = 30;
        StandardOutPath = "/var/log/tunnel.log";
        StandardErrorPath = "/var/log/tunnel.log";
      };

      home-manager.users.${userName} = {
        # ------------------------------------------------------------------------------------------
        # Assistant configuration
        # ------------------------------------------------------------------------------------------
        hakula.llm-assistants.auth.enableCorpGateway = lib.mkDefault true;
        agents.proxy.noProxy = [ gatewayHost ];

        # ------------------------------------------------------------------------------------------
        # Launchd agents (macOS)
        # ------------------------------------------------------------------------------------------
        launchd.agents.tunnel = {
          enable = true;
          config = {
            Label = "com.hakula.tunnel";
            ProgramArguments = [ "${tunnelScript}" ];
            RunAtLoad = true;
            KeepAlive.SuccessfulExit = false;
            ProcessType = "Standard";
            ThrottleInterval = 30;
            StandardOutPath = "${homeDir}/Library/Logs/tunnel.log";
            StandardErrorPath = "${homeDir}/Library/Logs/tunnel.log";
          };
        };
      };
    })
  ];
}
