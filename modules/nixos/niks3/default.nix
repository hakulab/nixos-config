# ==================================================================================================
# niks3 (S3-Backed Nix Binary Cache)
# ==================================================================================================

{
  config,
  lib,
  inputs,
  repoLib,
  caches,
  ...
}:

let
  cfg = config.hakula.services.niks3;

  mkNiks3Secret =
    name:
    repoLib.secrets.mkSecret {
      inherit name;
      owner = config.services.niks3.user;
      group = config.services.niks3.group;
      restartUnits = [ "niks3.service" ];
    };
in
{
  imports = [
    inputs.niks3.nixosModules.niks3
  ];

  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.niks3 = {
    enable = lib.mkEnableOption "niks3 S3-backed Nix binary cache server";

    port = lib.mkOption {
      type = lib.types.port;
      default = 5751;
      description = "Localhost port for the niks3 HTTP server";
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = "niks3.hakula.xyz";
      description = "Public hostname for the niks3 API server";
    };

    cacheUrl = lib.mkOption {
      type = lib.types.str;
      default = caches.niks3.url;
      description = "Public URL where the binary cache is served";
    };

    s3 = {
      endpoint = lib.mkOption {
        type = lib.types.str;
        example = "<account-id>.r2.cloudflarestorage.com";
        description = "S3-compatible endpoint hostname for cache storage";
      };

      bucket = lib.mkOption {
        type = lib.types.str;
        default = "nix-cache";
        description = "S3 bucket name for cache objects";
      };
    };

    githubOwners = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "hakulab" ];
      description = "GitHub owners whose public repos may push via OIDC from main and refs/tags/v*";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.services.postgresql.enable;
        message = "niks3 requires PostgreSQL. Enable it via hakula.services.postgresql.enable = true.";
      }
      {
        assertion = config.hakula.services.nginx.enable;
        message = "niks3 requires Nginx. Enable it via hakula.services.nginx.enable = true.";
      }
    ];

    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets = {
      niks3-api-token = mkNiks3Secret "niks3/api-token";
      niks3-r2-access-key-id = mkNiks3Secret "niks3/r2-access-key-id";
      niks3-r2-secret-access-key = mkNiks3Secret "niks3/r2-secret-access-key";
      niks3-signing-key = mkNiks3Secret "niks3/signing-key";
    };

    # ----------------------------------------------------------------------------------------------
    # niks3 service
    # ----------------------------------------------------------------------------------------------
    services.niks3 = {
      enable = true;
      httpAddr = "127.0.0.1:${toString cfg.port}";
      serverUrl = "https://${cfg.domain}";
      inherit (cfg) cacheUrl;

      database.createLocally = true;

      s3 = {
        inherit (cfg.s3) endpoint bucket;
        region = "auto";
        useSSL = true;
        accessKeyFile = config.sops.secrets.niks3-r2-access-key-id.path;
        secretKeyFile = config.sops.secrets.niks3-r2-secret-access-key.path;
      };

      apiTokenFile = config.sops.secrets.niks3-api-token.path;
      signKeyFiles = [
        config.sops.secrets.niks3-signing-key.path
      ];

      readProxy.enable = false;
      # R2 aborts incomplete uploads via its bucket lifecycle rule, and the scoped token only
      # grants Object Read & Write.
      abortIncompleteUploadsDays = 0;
      # Sort after cache.nixos.org (40) so upstream packages resolve there first.
      priority = 50;

      gc = {
        enable = true;
        olderThan = "720h";
        failedUploadsOlderThan = "6h";
        schedule = "daily";
        randomizedDelaySec = 1800;
      };

      oidc.providers.github = {
        issuer = "https://token.actions.githubusercontent.com";
        audience = "https://${cfg.domain}";
        boundClaims = {
          event_name = [
            "push"
            "schedule"
            "workflow_dispatch"
          ];
          repository_owner = cfg.githubOwners;
          repository_visibility = [ "public" ];
          ref = [
            "refs/heads/main"
            "refs/tags/v*"
          ];
        };
        scopes = [ "write" ];
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd service
    # ----------------------------------------------------------------------------------------------
    systemd.services.niks3 = repoLib.systemd.restartUnit;
  };
}
