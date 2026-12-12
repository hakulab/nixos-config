# ==================================================================================================
# LLM Assistant Providers and Profiles
# ==================================================================================================

{
  config,
  lib,
  inputs,
  corpHosts,
  modelPolicy,
  secretPath,
  ...
}:

let
  inherit (inputs.agents-nix.lib.models) localCatalog;
  inherit (cfg.auth) enableCorpGateway;
  inherit (config.agents.resolved) clientProfiles modelCatalog;

  cfg = config.hakula.llm-assistants;
  builtinModelDefaults = inputs.agents-nix.lib.models.defaultCatalog.defaults;
  geminiDefaults = config.agents.models.defaults.gemini or { };
  resolvedClaudeProfiles = clientProfiles.claude-code;

  mkGatewayDefaultProfile =
    client: name:
    lib.mkIf (enableCorpGateway && clientProfiles.${client} ? ${name}) (lib.mkDefault name);

  claudeOauthSecret = "llm-assistants/claude-oauth-token";
  googleAiStudioSecret = "llm-assistants/google-ai-studio-api-key";

  corpGateway = import ./corp-gateway.nix {
    inherit
      lib
      corpHosts
      modelCatalog
      resolvedClaudeProfiles
      secretPath
      ;
  };

  thirdParty = import ./third-party {
    inherit lib secretPath;
  };

  requiredSecrets = [
    claudeOauthSecret
    googleAiStudioSecret
  ]
  ++ thirdParty.requiredSecrets
  ++ lib.optionals enableCorpGateway corpGateway.requiredSecrets;
in
{
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Agents
    # ----------------------------------------------------------------------------------------------
    agents = {
      # --------------------------------------------------------------------------------------------
      # Models, providers, and profiles
      # --------------------------------------------------------------------------------------------
      models = {
        catalog = modelPolicy {
          inherit lib;
          inherit (localCatalog) models;
        };

        defaults = {
          local = lib.mapAttrs (_: lib.mkDefault) localCatalog.defaults.local;

          hybrid = {
            default = lib.mkDefault (geminiDefaults.default or builtinModelDefaults.gemini.default);
            flagship = lib.mkDefault (geminiDefaults.flagship or builtinModelDefaults.gemini.flagship);
            standard = lib.mkDefault (geminiDefaults.standard or builtinModelDefaults.gemini.standard);
            mini = lib.mkDefault config.agents.models.defaults.local.mini;
          };
        };

        familyApis.local = "openai-responses";

        workloadPolicy.local = {
          default = "high";
          flagship = "max";
          standard = "high";
          mini = "low";
        };
      };

      providers = {
        google-ai-studio.apiKeyFile = secretPath googleAiStudioSecret;
      }
      // thirdParty.providers
      // lib.optionalAttrs enableCorpGateway corpGateway.providers;

      profiles = {
        claude-oauth = {
          provider = null;
          oauthTokenFile = secretPath claudeOauthSecret;
          family = "claude";
          nativeWebSearch = true;
          clients = [ "claude-code" ];
        };

        google-ai-studio = {
          provider = "google-ai-studio";
          family = "gemini";
          clients = [ "agy" ];
        };
      }
      // thirdParty.profiles
      // lib.optionalAttrs enableCorpGateway corpGateway.profiles;

      modelCall = lib.mkIf enableCorpGateway corpGateway.modelCall;

      # --------------------------------------------------------------------------------------------
      # Per-assistant profile routing
      # --------------------------------------------------------------------------------------------
      claude-code = {
        auth = {
          defaultProfile = mkGatewayDefaultProfile "claude-code" "corp-gateway-google";
          profileOverrides = lib.mkIf enableCorpGateway (
            lib.filterAttrs (name: _: resolvedClaudeProfiles ? ${name}) corpGateway.claudeProfileOverrides
          );
        };
        statusline.costSources = lib.mkIf enableCorpGateway corpGateway.costSources;
      };

      codex.auth = {
        allowedProviders = [ "corp-gateway" ];
        allowedChannels = [
          "openai"
          "local"
        ];
      };

      omp.auth.defaultProfile = mkGatewayDefaultProfile "omp" "corp-gateway-google";

      oxide-code.auth.defaultProfile = mkGatewayDefaultProfile "oxide-code" "corp-gateway-google";
    };

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    hakula.secrets.required = lib.genAttrs (lib.unique requiredSecrets) (_: { });
  };
}
