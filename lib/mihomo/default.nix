# ==================================================================================================
# Mihomo Settings
# ==================================================================================================

{
  lib,
  mkNuCommand,
  proxy,
}:

let
  # ------------------------------------------------------------------------------------------------
  # Paths and ports
  # ------------------------------------------------------------------------------------------------
  mixedPort = 7897;
  # A nonstandard port reduces exposure to common browser fingerprinting probes.
  controllerPort = 59386;
  stateDir = "/var/lib/mihomo";
  updatedMarker = "${stateDir}/.updated";

  # ------------------------------------------------------------------------------------------------
  # Tailscale domains
  # ------------------------------------------------------------------------------------------------
  tailscaleDomains = [
    "beszel.hakula.xyz"
    "health.hakula.xyz"
    "niks3-private.hakula.xyz"
    "v-direct.hakula.xyz"
  ];

  # ------------------------------------------------------------------------------------------------
  # Base config
  # ------------------------------------------------------------------------------------------------
  mkBaseConfig =
    {
      cfg,
      tailscaleSocksPort,
    }:
    let
      localDomains = [
        "*"
        "+.lan"
        "+.local"
        "+.arpa"
      ];
      directUpstreams = [
        "https://doh.pub/dns-query"
        "https://dns.alidns.com/dns-query"
      ];
    in
    {
      # --------------------------------------------------------------------------------------------
      # Proxy ports
      # --------------------------------------------------------------------------------------------
      mixed-port = mixedPort;

      # --------------------------------------------------------------------------------------------
      # External control
      # --------------------------------------------------------------------------------------------
      external-controller = "127.0.0.1:${toString controllerPort}";

      # --------------------------------------------------------------------------------------------
      # Allow LAN
      # --------------------------------------------------------------------------------------------
      allow-lan = false;

      # --------------------------------------------------------------------------------------------
      # General
      # --------------------------------------------------------------------------------------------
      mode = "rule";
      log-level = "warning";
      ipv6 = true;
      unified-delay = true;
      tcp-concurrent = true;

      # --------------------------------------------------------------------------------------------
      # Auto update GEO
      # --------------------------------------------------------------------------------------------
      geo-auto-update = true;
      geo-update-interval = 24;

      # --------------------------------------------------------------------------------------------
      # Cache
      # --------------------------------------------------------------------------------------------
      profile = {
        store-selected = true;
        store-fake-ip = true;
      };

      # --------------------------------------------------------------------------------------------
      # TUN
      # --------------------------------------------------------------------------------------------
      tun = {
        enable = cfg.tun.enable;
        stack = "gvisor";
        auto-route = true;
        auto-detect-interface = true;
        mtu = 1500;
        dns-hijack = [
          "any:53"
          "tcp://any:53"
        ];
      };

      # --------------------------------------------------------------------------------------------
      # DNS
      # --------------------------------------------------------------------------------------------
      dns = {
        # ------------------------------------------------------------------------------------------
        # Basics
        # ------------------------------------------------------------------------------------------
        enable = true;
        ipv6 = true;
        use-system-hosts = true;

        # ------------------------------------------------------------------------------------------
        # Fake IP
        # ------------------------------------------------------------------------------------------
        enhanced-mode = "fake-ip";
        fake-ip-range = "198.18.0.1/16";
        fake-ip-range6 = "2001:2::/64";
        fake-ip-filter-mode = "blacklist";
        fake-ip-filter =
          localDomains
          ++ [
            "+.invalid"

            "ntp.*.com"
            "time.*.com"
            "+.pool.ntp.org"

            "+.stun.*.*"

            "+.msftconnecttest.com"
            "+.msftncsi.com"

            "localhost.ptlogin2.qq.com"

            "derp.hakula.xyz"
            "+.tailscale.com"
            "+.ts.net"
          ]
          ++ tailscaleDomains;

        # ------------------------------------------------------------------------------------------
        # Upstreams
        # ------------------------------------------------------------------------------------------
        default-nameserver = [
          "223.5.5.5"
          "119.29.29.29"
        ];
        nameserver = [
          "https://dns.google/dns-query#RULES"
          "https://cloudflare-dns.com/dns-query#RULES"
        ];
        direct-nameserver = directUpstreams;
        direct-nameserver-follow-policy = true;
        proxy-server-nameserver = directUpstreams;

        nameserver-policy =
          lib.genAttrs localDomains (_: "system")
          // {
            "+.invalid" = "rcode://name_error";
          }
          // lib.optionalAttrs (tailscaleSocksPort == null) {
            "+.ts.net" = "100.100.100.100";
          };
      };

      # --------------------------------------------------------------------------------------------
      # Sniffer
      # --------------------------------------------------------------------------------------------
      sniffer = {
        enable = true;
        parse-pure-ip = true;
        override-destination = true;

        sniff = {
          HTTP = {
            ports = [
              "80"
              "8080-8880"
            ];
          };
          TLS = {
            ports = [
              "443"
              "8443"
            ];
          };
          QUIC = {
            ports = [
              "443"
              "8443"
            ];
          };
        };

        skip-domain = [
          "+.lan"
          "+.local"
          "+.push.apple.com"
        ];
      };
    };
in
{
  inherit
    mixedPort
    controllerPort
    stateDir
    updatedMarker
    ;

  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  mkOptions = {
    enable = lib.mkEnableOption "Mihomo proxy service";
    tun.enable = lib.mkEnableOption "TUN mode, which routes all host traffic through mihomo";
  };

  # ------------------------------------------------------------------------------------------------
  # Packages
  # ------------------------------------------------------------------------------------------------
  mkPackages =
    {
      pkgs,
      cfg,
      tailscale,
      secretFile,
      subscriptionUrlFile,
      tailscaleSocksPort ? null,
    }:
    let
      # --------------------------------------------------------------------------------------------
      # Base config
      # --------------------------------------------------------------------------------------------
      baseConfig = mkBaseConfig {
        inherit
          cfg
          tailscaleSocksPort
          ;
      };

      # --------------------------------------------------------------------------------------------
      # Update command
      # --------------------------------------------------------------------------------------------
      updatePackage = mkNuCommand {
        inherit pkgs;
        name = "mihomo-update";
        script = ./update.nu;
        runtimeInputs = [
          pkgs.coreutils
          pkgs.curl
          pkgs.mihomo
        ];

        config = {
          inherit
            baseConfig
            secretFile
            subscriptionUrlFile
            ;
          configDir = stateDir;
          inherit (proxy) proxyVars;

          curlArgs = [
            "-fsSL"

            "--connect-timeout"
            "10"

            "--max-time"
            "60"
          ];

          prependProxies = lib.optionals (tailscaleSocksPort != null) [
            {
              name = "Tailscale";
              type = "socks5";
              server = "127.0.0.1";
              port = tailscaleSocksPort;
            }
          ];

          prependRuleProviders = {
            TailscaleBypass = {
              type = "inline";
              behavior = "classical";
              payload = [
                "PROCESS-NAME,tailscaled"
                "PROCESS-NAME,.tailscaled-wrapped"
                "DOMAIN,derp.hakula.xyz"
                "DOMAIN-SUFFIX,tailscale.com"
              ];
            };

            Tailscale = {
              type = "inline";
              behavior = "classical";
              payload =
                map (domain: "DOMAIN,${domain}") tailscaleDomains
                ++ [ "DOMAIN-SUFFIX,ts.net" ]
                ++ lib.optionals (tailscaleSocksPort != null) [
                  "IP-CIDR,${tailscale.ipv4Cidr}"
                ];
            };
          };

          prependRules =
            let
              tailscaleTarget = if tailscaleSocksPort == null then "DIRECT" else "Tailscale";
              noResolve = lib.optionalString (tailscaleSocksPort != null) ",no-resolve";
            in
            [
              "RULE-SET,TailscaleBypass,DIRECT"
              "RULE-SET,Tailscale,${tailscaleTarget}${noResolve}"
            ];
        };
      };

      # --------------------------------------------------------------------------------------------
      # Service scripts
      # --------------------------------------------------------------------------------------------
      startPackage = mkNuCommand {
        inherit pkgs;
        name = "mihomo-start";
        script = ./start.nu;
        runtimeInputs = [
          pkgs.mihomo
          updatePackage
        ];
        flags = {
          config-dir = stateDir;
          external-ui = toString pkgs.metacubexd;
        };
      };

      checkPortPackage = mkNuCommand {
        inherit pkgs;
        name = "mihomo-check-port";
        script = ./check-port.nu;
        runtimeInputs = [ pkgs.iproute2 ];
        flags.port = toString mixedPort;
      };
    in
    {
      update = updatePackage;
      start = startPackage;

      # Go keeps an inherited SIG_IGN for SIGHUP until signal.Notify, so an early reload cannot kill
      # the start script or mihomo before mihomo handles it.
      startCommand = [
        (lib.getExe' pkgs.coreutils "env")
        "--ignore-signal=HUP"
        (lib.getExe startPackage)
      ];

      bin = lib.getExe pkgs.mihomo;
      checkPort = lib.getExe checkPortPackage;
    };
}
