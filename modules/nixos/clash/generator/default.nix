# ==================================================================================================
# Clash Subscription Generator
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  repoLib,
  servers,
  tailscale,
}:

let
  # ------------------------------------------------------------------------------------------------
  # Settings
  # ------------------------------------------------------------------------------------------------
  levels = [
    "user"
    "admin"
  ];

  regionOrder = [
    "us"
    "sg"
  ];

  regionFlags = {
    us = "🇺🇸";
    sg = "🇸🇬";
  };

  sniHost = config.hakula.network.realitySniHost;

  chromeMajor = lib.versions.major pkgs.chromium.version;
  wsUserAgent = lib.concatStringsSep " " [
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"
    "AppleWebKit/537.36 (KHTML, like Gecko)"
    "Chrome/${chromeMajor}.0.0.0"
    "Safari/537.36"
  ];

  # ------------------------------------------------------------------------------------------------
  # Server helpers
  # ------------------------------------------------------------------------------------------------
  regionOf =
    id:
    let
      parts = lib.splitString "-" id;
    in
    if lib.length parts > 1 then lib.concatStringsSep "-" (lib.init parts) else id;

  regionRank = region: lib.lists.findFirstIndex (r: r == region) (lib.length regionOrder) regionOrder;

  compareServer =
    a: b:
    let
      rankA = regionRank (regionOf a.name);
      rankB = regionRank (regionOf b.name);
    in
    if rankA != rankB then rankA < rankB else a.name < b.name;

  sortedServers = lib.sort compareServer (repoLib.proxy.rules.proxyServers servers);

  # ------------------------------------------------------------------------------------------------
  # Proxy & level builders
  # ------------------------------------------------------------------------------------------------
  levelRank =
    level: lib.lists.findFirstIndex (l: l == level) (throw "Unknown proxy level: ${level}") levels;

  mkServerProxies =
    server:
    let
      flag = regionFlags.${regionOf server.name} or "🏳️";
      displayName = "${flag} ${lib.toUpper server.name}";
    in
    [
      {
        name = "${displayName} (REALITY)";
        type = "vless";
        server = "${server.name}.hakula.xyz";
        port = 443;
        network = "tcp";
        tls = true;
        udp = true;
        flow = "xtls-rprx-vision";
        servername = sniHost;
        reality-opts = {
          public-key = "bHzc9AjLZiUGoZBGvDmo7XBcewkh9Vqukvzb8CTBnVQ";
          support-x25519mlkem768 = true;
        };
        client-fingerprint = "safari";
      }

      {
        name = "${displayName} (WS + CDN)";
        type = "vless";
        server = "${server.name}-cdn.hakula.xyz";
        port = 443;
        network = "ws";
        tls = true;
        udp = true;
        ws-opts = {
          path = "/ws";
          headers = {
            User-Agent = wsUserAgent;
          };
        };
        client-fingerprint = "chrome";
      }
    ];

  tailscaleOverride = {
    name = "Tailscale Rules";
    desc = "Tailscale internal domains and Fake-IP bypass for Hakula Tailnet";
    rules = map (domain: "DOMAIN,${domain},Tailnet") tailscale.domains ++ [
      "DOMAIN-SUFFIX,ts.net,Tailnet"
      "IP-CIDR,${tailscale.ipv4Cidr},Tailnet,no-resolve"
    ];
    dns = {
      fake-ip-filter = tailscale.domains ++ [
        "derp.hakula.xyz"
        "+.tailscale.com"
        "+.ts.net"
      ];
    };
  };

  mkLevelConfig =
    level:
    let
      rank = levelRank level;
      admitted = builtins.filter (server: rank >= levelRank server.proxyLevel) sortedServers;
      levelProxies = lib.concatMap mkServerProxies admitted;
    in
    {
      proxies = levelProxies;
      proxy-groups = [
        {
          name = "PROXY";
          type = "select";
          proxies = map (proxy: proxy.name) levelProxies;
        }
      ];
    }
    // lib.optionalAttrs (level == "admin") {
      overrides = {
        tailscale = tailscaleOverride;
      };
    };

  # ------------------------------------------------------------------------------------------------
  # Render config
  # ------------------------------------------------------------------------------------------------
  mihomoRules = repoLib.proxy.rules.mkMihomoConfig { inherit servers; };

  renderConfig = {
    usersFile = config.sops.secrets.clash-users.path;
    outputDir = "/var/lib/clash-generator";

    levels = lib.genAttrs levels mkLevelConfig;

    inherit (mihomoRules) rule-providers rules;
  };
in
repoLib.mkNuCommand {
  inherit pkgs;
  name = "clash-generator";
  script = ./render-config.nu;
  runtimeInputs = [ pkgs.coreutils ];
  config = renderConfig;
}
