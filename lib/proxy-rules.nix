# ==================================================================================================
# Proxy Rules
# Single source of truth for Mihomo rule-providers/rules and hosted Shadowrocket files.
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
  clashRulesBaseUrl = "https://cdn.jsdelivr.net/gh/Loyalsoldier/clash-rules@release";
  surgeRulesBaseUrl = "https://cdn.jsdelivr.net/gh/Loyalsoldier/surge-rules@release";

  # ------------------------------------------------------------------------------------------------
  # Rule table
  # ------------------------------------------------------------------------------------------------
  ruleEntries = [
    {
      kind = "inline";
      name = "Hakula";
      policy = "DIRECT";
      noResolve = true;
    }

    {
      kind = "hosted";
      name = "Telemetry";
      file = "telemetry.list";
      policy = "REJECT";
    }

    {
      kind = "loyalsoldier-domain";
      name = "Reject";
      slug = "reject";
      policy = "REJECT";
    }

    {
      kind = "hosted";
      name = "CustomProxy";
      file = "custom-proxy.list";
      policy = "PROXY";
    }

    {
      kind = "loyalsoldier-domain";
      name = "iCloud";
      slug = "icloud";
      policy = "DIRECT";
    }

    {
      kind = "loyalsoldier-domain";
      name = "Apple";
      slug = "apple";
      policy = "DIRECT";
    }

    {
      kind = "loyalsoldier-domain";
      name = "Google";
      slug = "google";
      policy = "PROXY";
    }

    {
      kind = "loyalsoldier-domain";
      name = "GFW";
      slug = "gfw";
      policy = "PROXY";
    }

    {
      kind = "loyalsoldier-domain";
      name = "Proxy";
      slug = "proxy";
      policy = "PROXY";
    }

    {
      kind = "loyalsoldier-domain";
      name = "Direct";
      slug = "direct";
      policy = "DIRECT";
    }

    {
      kind = "loyalsoldier-ipcidr";
      name = "LAN";
      slug = "lancidr";
      policy = "DIRECT";
      noResolve = true;
      # surge-rules omits lancidr.txt, so Shadowrocket uses its built-in LAN ruleset.
      shadowrocketBuiltin = "LAN";
    }

    {
      kind = "loyalsoldier-ipcidr";
      name = "Telegram";
      slug = "telegramcidr";
      policy = "PROXY";
      noResolve = true;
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

  mkHakulaPayload =
    servers:
    [
      "DOMAIN-SUFFIX,hakula.xyz"
    ]
    ++ map ipRule (lib.sort (a: b: a.name < b.name) (lib.attrValues servers));

  mkHttpRuleProvider =
    {
      behavior,
      format ? null,
      url,
      path,
    }:
    {
      type = "http";
      inherit behavior url path;
      interval = 86400;
    }
    // lib.optionalAttrs (format != null) { inherit format; };

  writeLines =
    pkgs: name: lines:
    pkgs.writeText name (lib.concatStringsSep "\n" lines + "\n");

  # ------------------------------------------------------------------------------------------------
  # Mihomo builders
  # ------------------------------------------------------------------------------------------------
  mkMihomoProvider =
    servers: entry:
    if entry.kind == "inline" then
      {
        ${entry.name} = {
          type = "inline";
          behavior = "classical";
          payload = mkHakulaPayload servers;
        };
      }
    else if entry.kind == "hosted" then
      {
        ${entry.name} = mkHttpRuleProvider {
          behavior = "classical";
          format = "text";
          url = "${rulesBaseUrl}/${entry.file}";
          path = "./ruleset/${entry.file}";
        };
      }
    else if entry.kind == "loyalsoldier-domain" then
      {
        ${entry.name} = mkHttpRuleProvider {
          behavior = "domain";
          url = "${clashRulesBaseUrl}/${entry.slug}.txt";
          path = "./ruleset/${entry.slug}.yaml";
        };
      }
    else if entry.kind == "loyalsoldier-ipcidr" then
      {
        ${entry.name} = mkHttpRuleProvider {
          behavior = "ipcidr";
          url = "${clashRulesBaseUrl}/${entry.slug}.txt";
          path = "./ruleset/${entry.slug}.yaml";
        };
      }
    else
      { };

  mkMihomoRule =
    entry:
    if entry.kind == "geoip" then
      "GEOIP,${entry.country},${entry.policy}"
    else if entry.kind == "final" then
      "MATCH,${entry.policy}"
    else
      "RULE-SET,${entry.name},${entry.policy}${
        lib.optionalString (entry.noResolve or false) ",no-resolve"
      }";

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
    if entry.kind == "inline" then
      map (
        rule:
        "${rule},${entry.policy}${
          lib.optionalString ((entry.noResolve or false) && lib.hasPrefix "IP-CIDR" rule) ",no-resolve"
        }"
      ) (mkHakulaPayload servers)
    else if entry.kind == "hosted" then
      [ "RULE-SET,${rulesBaseUrl}/${entry.file},${entry.policy}" ]
    else if entry.kind == "loyalsoldier-domain" then
      [ "DOMAIN-SET,${surgeRulesBaseUrl}/${entry.slug}.txt,${entry.policy}" ]
    else if entry.kind == "loyalsoldier-ipcidr" then
      if entry ? shadowrocketBuiltin then
        [ "RULE-SET,${entry.shadowrocketBuiltin},${entry.policy}" ]
      else
        [
          "RULE-SET,${surgeRulesBaseUrl}/ruleset/${entry.slug}.txt,${entry.policy}${
            lib.optionalString (entry.noResolve or false) ",no-resolve"
          }"
        ]
    else if entry.kind == "geoip" then
      [ "GEOIP,${entry.country},${entry.policy}" ]
    else if entry.kind == "final" then
      [ "FINAL,${entry.policy}" ]
    else
      throw "Unknown proxy rule entry kind: ${entry.kind}";
in
{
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
