# ==================================================================================================
# LLM Gateway Model Policy
# ==================================================================================================

{
  lib,
  models,
}:

let
  freeCost = {
    input = 0;
    output = 0;
    cacheRead = 0;
    cacheWrite = 0;
  };

  aliases = {
    "kimi-k3.1-pro".channelId.local = "local_v2/Kimi-K3.1-Pro";
    "deepseek-v4.1-flash".channelId.local = "local_v2/DeepSeek-V4.1-Flash-1214";

    # Temporary workaround until corp-gateway supports gemini-helium.
    "gemini-helium".channelId.google = "gemini-4-hydrogen";
  };
in
lib.recursiveUpdate (builtins.mapAttrs (
  _: model: lib.recursiveUpdate model { channelBilledCost.local = freeCost; }
) models) aliases
