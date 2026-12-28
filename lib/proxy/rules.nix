# ==================================================================================================
# Proxy Rules
# ==================================================================================================

{
  lib,
  telemetry,
}:

let
  # ------------------------------------------------------------------------------------------------
  # Base URLs
  # ------------------------------------------------------------------------------------------------
  rulesBaseUrl = "https://clash.hakula.xyz/rules";
  metaRulesBaseUrl = "https://cdn.jsdelivr.net/gh/MetaCubeX/meta-rules-dat@meta/geo";
  surgeRulesBaseUrl = "https://cdn.jsdelivr.net/gh/Loyalsoldier/surge-rules@release";

  # ------------------------------------------------------------------------------------------------
  # Rule table
  # ------------------------------------------------------------------------------------------------
  ruleEntries = [
    {
      kind = "rule";
      rule = "DOMAIN,derp.hakula.xyz";
      policy = "DIRECT";
    }
    {
      kind = "rule";
      rule = "DOMAIN-SUFFIX,tailscale.com";
      policy = "DIRECT";
    }
    {
      kind = "hosted";
      name = "CustomProxy";
      file = "custom-proxy.list";
      policy = "PROXY";
    }
    {
      kind = "inline";
      name = "Hakula";
      policy = "DIRECT";
      noResolve = true;
    }
    {
      kind = "ipcidr";
      name = "LAN";
      metaSlug = "private";
      policy = "DIRECT";
      noResolve = true;
      # surge-rules omits lancidr.txt, so Shadowrocket uses its built-in LAN ruleset.
      shadowrocketBuiltin = "LAN";
    }
    {
      kind = "hosted";
      name = "Telemetry";
      file = "telemetry.list";
      policy = "REJECT";
    }
    {
      kind = "domain";
      name = "Reject";
      metaSlug = "category-ads-all";
      surgeSlug = "reject";
      policy = "REJECT";
    }
    {
      kind = "domain";
      name = "GFW";
      metaSlug = "gfw";
      surgeSlug = "gfw";
      policy = "PROXY";
    }
    {
      kind = "ipcidr";
      name = "Telegram";
      metaSlug = "telegram";
      surgeSlug = "telegramcidr";
      policy = "PROXY";
      noResolve = true;
    }
    {
      kind = "domain";
      name = "iCloud";
      metaSlug = "icloud";
      surgeSlug = "icloud";
      policy = "DIRECT";
    }
    {
      kind = "domain";
      name = "Apple";
      metaSlug = "apple-cn";
      surgeSlug = "apple";
      policy = "DIRECT";
    }
    {
      kind = "domain";
      name = "Direct";
      metaSlug = "cn";
      surgeSlug = "direct";
      policy = "DIRECT";
    }
    {
      kind = "geoip";
      country = "CN";
      policy = "DIRECT";
    }
    {
      kind = "final";
      policy = "PROXY";
    }
  ];

  # ------------------------------------------------------------------------------------------------
  # Helpers
  # ------------------------------------------------------------------------------------------------
  ipToCidr =
    ip:
    if lib.hasInfix "/" ip then
      ip
    else if lib.hasInfix ":" ip then
      "${ip}/128"
    else
      "${ip}/32";

  ipRule =
    server: "${if lib.hasInfix ":" server.ip then "IP-CIDR6" else "IP-CIDR"},${ipToCidr server.ip}";

  proxyServers = servers: lib.filter (server: server ? proxyLevel) (lib.attrValues servers);

  mkHakulaPayload =
    servers:
    [
      "DOMAIN-SUFFIX,hakula.xyz"
    ]
    ++ map ipRule (lib.sort (a: b: a.name < b.name) (proxyServers servers));

  mkHttpRuleProvider =
    {
      behavior,
      format,
      url,
      path,
    }:
    {
      type = "http";
      inherit
        behavior
        format
        url
        path
        ;
      interval = 86400;
    };

  writeLines =
    pkgs: name: lines:
    pkgs.writeText name (lib.concatStringsSep "\n" lines + "\n");

  # ------------------------------------------------------------------------------------------------
  # Mihomo builders
  # ------------------------------------------------------------------------------------------------
  mkMihomoProvider =
    servers: entry:
    {
      rule = { };

      inline = {
        ${entry.name} = {
          type = "inline";
          behavior = "classical";
          payload = mkHakulaPayload servers;
        };
      };

      hosted = {
        ${entry.name} = mkHttpRuleProvider {
          behavior = "classical";
          format = "text";
          url = "${rulesBaseUrl}/${entry.file}";
          path = "./ruleset/${entry.file}";
        };
      };

      domain = {
        ${entry.name} = mkHttpRuleProvider {
          behavior = "domain";
          format = "mrs";
          url = "${metaRulesBaseUrl}/geosite/${entry.metaSlug}.mrs";
          path = "./ruleset/${entry.metaSlug}.mrs";
        };
      };

      ipcidr = {
        ${entry.name} = mkHttpRuleProvider {
          behavior = "ipcidr";
          format = "mrs";
          url = "${metaRulesBaseUrl}/geoip/${entry.metaSlug}.mrs";
          path = "./ruleset/${entry.metaSlug}.mrs";
        };
      };

      geoip = { };

      final = { };
    }
    .${entry.kind};

  mkMihomoRule =
    entry:
    let
      ruleSet = "RULE-SET,${entry.name},${entry.policy}${
        lib.optionalString (entry.noResolve or false) ",no-resolve"
      }";
    in
    {
      rule = "${entry.rule},${entry.policy}";
      inline = ruleSet;
      hosted = ruleSet;
      domain = ruleSet;
      ipcidr = ruleSet;
      geoip = "GEOIP,${entry.country},${entry.policy}";
      final = "MATCH,${entry.policy}";
    }
    .${entry.kind};

  # ------------------------------------------------------------------------------------------------
  # Shadowrocket builders
  # ------------------------------------------------------------------------------------------------
  shadowrocketSkipProxy = [
    "192.168.0.0/16"
    "10.0.0.0/8"
    "172.16.0.0/12"
    "100.64.0.0/10"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "fe80::/10"
    "localhost"
    "*.local"
    "captive.apple.com"
    "sequoia.apple.com"
    "seed-sequoia.siri.apple.com"
  ];

  shadowrocketTunExcludedRoutes = [
    "10.0.0.0/8"
    "100.64.0.0/10"
    "127.0.0.0/8"
    "169.254.0.0/16"
    "172.16.0.0/12"
    "192.0.0.0/24"
    "192.168.0.0/16"
    "224.0.0.0/4"
    "240.0.0.0/4"
    "255.255.255.255/32"
  ];

  shadowrocketGeneral = [
    "[General]"
    "bypass-system = true"
    "skip-proxy = ${lib.concatStringsSep ", " shadowrocketSkipProxy}"
    "tun-excluded-routes = ${lib.concatStringsSep ", " shadowrocketTunExcludedRoutes}"
    "dns-server = system"
    "dns-direct-system = true"
    "ipv6 = false"
    "prefer-ipv6 = false"
    "icmp-auto-reply = true"
    "private-ip-answer = true"
  ];

  mkShadowrocketRules =
    servers: entry:
    {
      rule = [ "${entry.rule},${entry.policy}" ];

      inline = map (
        rule:
        "${rule},${entry.policy}${
          lib.optionalString ((entry.noResolve or false) && lib.hasPrefix "IP-CIDR" rule) ",no-resolve"
        }"
      ) (mkHakulaPayload servers);

      hosted = [ "RULE-SET,${rulesBaseUrl}/${entry.file},${entry.policy}" ];

      domain = [ "DOMAIN-SET,${surgeRulesBaseUrl}/${entry.surgeSlug}.txt,${entry.policy}" ];

      ipcidr =
        if entry ? shadowrocketBuiltin then
          [ "RULE-SET,${entry.shadowrocketBuiltin},${entry.policy}" ]
        else
          [
            "RULE-SET,${surgeRulesBaseUrl}/ruleset/${entry.surgeSlug}.txt,${entry.policy}${
              lib.optionalString (entry.noResolve or false) ",no-resolve"
            }"
          ];

      geoip = [ "GEOIP,${entry.country},${entry.policy}" ];

      final = [ "FINAL,${entry.policy}" ];
    }
    .${entry.kind};
in
{
  inherit proxyServers;

  mkMihomoConfig =
    {
      servers,
    }:
    {
      rule-providers = lib.foldl' (acc: entry: acc // mkMihomoProvider servers entry) { } ruleEntries;
      rules = map mkMihomoRule ruleEntries;
    };

  mkHostedFiles =
    {
      pkgs,
      domains,
      servers,
    }:
    {
      "custom-proxy.list" = writeLines pkgs "custom-proxy.list" (
        map (domain: "DOMAIN-SUFFIX,${domain}") domains.proxy
      );

      "telemetry.list" = writeLines pkgs "telemetry.list" (telemetry.classicalRules domains.telemetry);

      "shadowrocket.conf" = writeLines pkgs "shadowrocket.conf" (
        shadowrocketGeneral
        ++ [
          ""
          "[Rule]"
        ]
        ++ lib.concatMap (mkShadowrocketRules servers) ruleEntries
      );
    };
}
