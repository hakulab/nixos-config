# ==================================================================================================
# Corporate Gateway Provider
# ==================================================================================================

{
  lib,
  corpHosts,
  modelCatalog,
  resolvedClaudeProfiles,
  secretPath,
}:

let
  baseUrl = corpHosts.llmGatewayUrl;
  caSecret = "llm-assistants/corp-gateway/cachain.crt";
  portalTokenSecret = "llm-assistants/corp-gateway/portal-token";
  tokenSecretFor = client: "llm-assistants/corp-gateway/api-key/${client}";

  # The gateway injects its MCP tools into every model request unless this header names the clients
  # to keep. Naming none keeps the tools on the MCP server, and OMP drops empty header values, so
  # it cannot be blank.
  extraHeaders.x-bf-mcp-include-clients = "none";

  # ------------------------------------------------------------------------------------------------
  # Channels and profiles
  # ------------------------------------------------------------------------------------------------
  channels = {
    openai = {
      family = "gpt";
      nativeWebSearch = true;
    };

    google = {
      family = "gemini";
      nativeWebSearch = false;
    };

    local = {
      family = "local";
      nativeWebSearch = false;
    };
  };

  channelProfiles = lib.mapAttrs' (
    channel: spec:
    lib.nameValuePair "corp-gateway-${channel}" (
      spec
      // {
        inherit channel;
        provider = "corp-gateway";
      }
    )
  ) channels;

  profiles = channelProfiles // {
    corp-gateway-hybrid = {
      provider = "corp-gateway";
      defaultsKey = "hybrid";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Claude Code per-profile workarounds
  # ------------------------------------------------------------------------------------------------
  localMiniKey = modelCatalog.defaults.local.mini;
  localMiniId = modelCatalog.models.${localMiniKey}.channelId.local or localMiniKey;
  localDefaultModel = modelCatalog.models.${modelCatalog.defaults.local.default};

  claudeProfileExtras = {
    corp-gateway-openai.nativeWebSearch = false;

    # Gemini Helium ignores `thinking: disabled`, truncating tight-budget helpers such as auto-mode
    # Stage 1. The gateway Google Anthropic Messages SSE route appends `redacted_thinking` after
    # `text`, breaking prompt Stop hook JSON validation, which uses `ANTHROPIC_SMALL_FAST_MODEL`.
    corp-gateway-google.extraEnv = {
      ANTHROPIC_SMALL_FAST_MODEL = localMiniId;
      CLAUDE_CODE_AUTO_MODE_MODEL = localMiniId;
    };

    corp-gateway-local.extraEnv.CLAUDE_CODE_MAX_CONTEXT_TOKENS = toString localDefaultModel.contextWindow;
  };

  claudeProfileOverrides = lib.mapAttrs (
    name: _:
    let
      extras = claudeProfileExtras.${name} or { };
      capabilityModelId =
        extras.extraEnv.CLAUDE_CODE_AUTO_MODE_MODEL or extras.extraEnv.ANTHROPIC_SMALL_FAST_MODEL
          or resolvedClaudeProfiles.${name}.workloads.mini.modelId;
    in
    extras
    // {
      extraEnv = {
        # Undocumented: `-` clears `rejects_disabled_thinking` (matched against lowercased model
        # IDs), which Claude Code assumes on uncataloged gateway models, so prompt hooks and the
        # auto-mode classifier disable thinking.
        CLAUDE_CODE_MODEL_CAPABILITIES = "${lib.toLower capabilityModelId}=-rejects_disabled_thinking";
      }
      // (extras.extraEnv or { });
    }
  ) profiles;

  # ------------------------------------------------------------------------------------------------
  # Client API keys
  # ------------------------------------------------------------------------------------------------
  providerClients = [
    "claude-code"
    "codex"
    "omp"
    "oxide-code"
  ];

  # Background `modelCall` clients that only call `corp-gateway` via hooks rather than using it as
  # an interactive profile provider.
  modelCallClients = [
    "agy"
    "prose-polish"
  ];
in
{
  providers.corp-gateway = {
    inherit baseUrl;

    apiUrls = {
      anthropic-messages = "${baseUrl}/anthropic";
      openai-responses = "${baseUrl}/v1";
    };

    clientApiKeyFiles = lib.genAttrs providerClients (client: secretPath (tokenSecretFor client));
    caCertFile = secretPath caSecret;
    inherit extraHeaders;
    extraEnv.CLAUDE_CODE_ATTRIBUTION_HEADER = "0";
    inherit channels;
  };

  inherit profiles;

  modelCall = {
    enable = true;
    provider = "corp-gateway";
    clientApiKeyFiles = lib.genAttrs modelCallClients (client: secretPath (tokenSecretFor client));
  };

  inherit claudeProfileOverrides;

  costSources = [
    {
      id = "corp-gateway";

      match.env_prefix = {
        ANTHROPIC_BASE_URL = baseUrl;
      };

      source = {
        type = "http";
        url = "${corpHosts.llmGatewayPortalUrl}/api/portal/monitoring/kpi";
        query = {
          start_time = "{start_utc}";
          end_time = "{end_utc}";
          owner = "self";
        };
        auth = {
          type = "bearer_file";
          path = secretPath portalTokenSecret;
        };
        ca_file = secretPath caSecret;
        no_proxy = true;
        extract = [
          "current"
          "total_cost"
        ];
      };
    }
  ];

  requiredSecrets = map tokenSecretFor (providerClients ++ modelCallClients) ++ [
    caSecret
    portalTokenSecret
  ];
}
