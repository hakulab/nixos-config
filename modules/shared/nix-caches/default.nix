# ==================================================================================================
# Nix Binary Caches
# ==================================================================================================

{
  config,
  lib,
  caches,
  ...
}:

let
  cfg = config.hakula.nix;
  cacheNameType = lib.types.enum (lib.attrNames caches);
  publicCaches = lib.attrNames (lib.filterAttrs (_: cache: !(cache.private or false)) caches);
  selected = lib.attrVals (lib.unique (cfg.caches ++ cfg.extraCaches)) caches;
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.nix = {
    caches = lib.mkOption {
      type = lib.types.listOf cacheNameType;
      default = publicCaches;
      description = "Names from data/caches.nix whose substituters and public keys the host trusts";
    };

    extraCaches = lib.mkOption {
      type = lib.types.listOf cacheNameType;
      default = [ ];
      description = "Additional cache names from data/caches.nix appended to hakula.nix.caches";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config.nix.settings = {
    extra-substituters = lib.catAttrs "url" selected;
    extra-trusted-public-keys = lib.catAttrs "key" selected;
    narinfo-cache-positive-ttl = 3600;
  };
}
