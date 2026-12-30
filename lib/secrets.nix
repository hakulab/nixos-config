# ==================================================================================================
# Secrets Helper Library
# ==================================================================================================

{
  lib,
  secretsDir ? "/run/secrets",
}:

let
  secretsRoot = ../secrets;

  yaml = file: key: {
    sopsFile = lib.path.append secretsRoot file;
    format = "yaml";
    inherit key;
  };

  wholeFile = file: format: {
    sopsFile = lib.path.append secretsRoot file;
    inherit format;
    key = "";
  };

  bundle = file: keys: lib.genAttrs keys (yaml file);

  hostBundle =
    host: keys:
    lib.listToAttrs (
      map (key: {
        name = "${host}/${key}";
        value = yaml "${host}.yaml" key;
      }) keys
    );

  catalog =
    # ----------------------------------------------------------------------------------------------
    # Developer tools
    # ----------------------------------------------------------------------------------------------
    bundle "developer-tools.yaml" [
      "github/pat"
      "llm-assistants/claude-oauth-token"
      "llm-assistants/google-ai-studio-api-key"
      "llm-assistants/mcp/context7-api-key"
      "llm-assistants/mcp/exa-api-key"
      "llm-assistants/telegram-bot-token"
      "llm-assistants/third-party/ikuncode-api-key"
      "llm-assistants/third-party/yescode-api-key"
      "wakatime/api-key"
    ]
    // bundle "work-tools.yaml" [
      "gitlab/pat"
      "llm-assistants/mcp/confluence-pat"
    ]
    # ----------------------------------------------------------------------------------------------
    # Corp secrets
    # ----------------------------------------------------------------------------------------------
    // bundle "corp.yaml" [
      "llm-assistants/corp-gateway/api-key/agy"
      "llm-assistants/corp-gateway/api-key/claude-code"
      "llm-assistants/corp-gateway/api-key/codex"
      "llm-assistants/corp-gateway/api-key/omp"
      "llm-assistants/corp-gateway/api-key/oxide-code"
      "llm-assistants/corp-gateway/api-key/prose-polish"
      "llm-assistants/corp-gateway/cachain.crt"
      "llm-assistants/corp-gateway/portal-token"
    ]
    // bundle "devvm.yaml" [ "devvm/proxy-url" ]
    # ----------------------------------------------------------------------------------------------
    # Monitoring secrets
    # ----------------------------------------------------------------------------------------------
    // bundle "beszel.yaml" [
      "beszel/agent-token"
      "beszel/hub-key"
    ]
    // bundle "healthchecks.yaml" [
      "healthchecks/ping-key"
    ]
    # ----------------------------------------------------------------------------------------------
    # Server secrets
    # ----------------------------------------------------------------------------------------------
    // bundle "servers.yaml" [
      "backup/b2-access-key-id"
      "backup/b2-secret-access-key"
      "backup/restic-password"
      "cloudflare/dns-api-token"
      "xray/reality-private-key"
    ]
    // {
      "builders/ssh-key" = wholeFile "builders-ssh-key" "binary";
      "xray/users.json" = wholeFile "xray/users.json" "json";
    }
    # ----------------------------------------------------------------------------------------------
    # Host-specific secrets
    # ----------------------------------------------------------------------------------------------
    // bundle "us-1.yaml" [
      "backup/b2-mirror/hakula/b2-access-key-id"
      "backup/b2-mirror/hakula/b2-secret-access-key"
      "backup/b2-mirror/hakula/crypt-password"
      "backup/b2-mirror/hakula/crypt-salt"
      "backup/gdrive/client-id"
      "backup/gdrive/client-secret"
      "backup/gdrive/token"
      "backup/mail/gmail-password"
      "backup/mail/hakula-password"
      "backup/mail/qq-password"
      "backup/mail/restic-password"
      "peertube/b2-access-key-id"
      "peertube/b2-secret-access-key"
      "peertube/secret"
    ]
    // hostBundle "us-2" [
      "backup/b2-access-key-id"
      "backup/b2-secret-access-key"
      "backup/restic-password"
      "cloudflare/dns-api-token"
    ]
    // bundle "us-2.yaml" [
      "beszel/heartbeat-url"
      "healthchecks/heartbeat-url"
      "healthchecks/secret-key"
      "vaultwarden/push-installation-id"
      "vaultwarden/push-installation-key"
    ]
    // hostBundle "us-3" [
      "cloudflare/dns-api-token"
    ]
    // bundle "us-3.yaml" [
      "niks3/api-token"
      "niks3/r2-access-key-id"
      "niks3/r2-secret-access-key"
      "niks3/signing-key"
      "niks3-private/api-token"
      "niks3-private/r2-access-key-id"
      "niks3-private/r2-secret-access-key"
      "niks3-private/signing-key"
    ]
    // hostBundle "us-4" [
      "aria2/rpc-secret"
      "niks3/api-token"
      "niks3/r2-access-key-id"
      "niks3/r2-secret-access-key"
      "niks3/signing-key"
      "niks3-private/api-token"
      "niks3-private/r2-access-key-id"
      "niks3-private/r2-secret-access-key"
      "niks3-private/signing-key"
    ]
    // bundle "us-4.yaml" [
      "umami/app-secret"
      "umami/db-password"
      "wakapi/cookie-key"
      "wakapi/password-salt"
    ]
    # ----------------------------------------------------------------------------------------------
    # Workstation secrets
    # ----------------------------------------------------------------------------------------------
    // bundle "macbook.yaml" [
      "aria2/rpc-secret"
      "betterdisplay/email"
      "betterdisplay/key"
      "drivedx/license"
      "llm-assistants/mcp/holdingnotes-token"
      "mail-archive/hakula-password"
      "mail-archive/qq-password"
    ]
    // bundle "wsl.yaml" [
      "feishu/caldav/password"
      "feishu/caldav/url"
      "feishu/caldav/username"
      "feishu/cli/app-id"
      "feishu/cli/app-secret"
    ]
    // bundle "workstations.yaml" [
      "mihomo/secret"
      "mihomo/subscription-url"
    ]
    // {
      "rclone/config" = wholeFile "rclone.ini" "ini";
    };

  lookup =
    name: catalog.${name} or (throw "Unknown secret `${name}` (add it to lib/secrets.nix catalog)");

  secretPath = name: "${secretsDir}/${name}";

  mkSecret =
    {
      name,
      sopsFile ? (lookup name).sopsFile,
      format ? (lookup name).format,
      key ? (lookup name).key,
      owner ? "root",
      group ? null,
      mode ? "0400",
      path ? null,
      restartUnits ? [ ],
      reloadUnits ? [ ],
    }:
    {
      inherit
        sopsFile
        format
        key
        owner
        mode
        ;
    }
    // lib.optionalAttrs (group != null) { inherit group; }
    // lib.optionalAttrs (path != null) { inherit path; }
    // lib.optionalAttrs (restartUnits != [ ]) { inherit restartUnits; }
    // lib.optionalAttrs (reloadUnits != [ ]) { inherit reloadUnits; };
in
{
  inherit
    secretPath
    mkSecret
    ;

  mkRequiredUserSecrets =
    {
      homeConfig,
      user,
    }:
    let
      inherit (homeConfig.hakula.secrets) required;
      pathCollisions = lib.filter (g: builtins.length g > 1) (
        builtins.attrValues (builtins.groupBy (n: required.${n}.path) (builtins.attrNames required))
      );

      formatGroups = lib.concatMapStringsSep "; " (g: lib.concatStringsSep " == " g);
    in
    assert lib.assertMsg (pathCollisions == [ ]) ''
      hakula.secrets.required entries share a destination path: ${formatGroups pathCollisions}
      (each `path` override must be unique because the second decrypt would overwrite the first)
    '';

    lib.mapAttrs (
      _: spec:
      mkSecret {
        inherit (spec) name path;
        owner = user.name;
        inherit (user) group;
      }
    ) required;
}
