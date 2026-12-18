# ==================================================================================================
# PeerTube (Video Streaming Platform)
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  backblaze,
  repoLib,
  ...
}:

let
  cfg = config.hakula.services.peertube;

  domain = "v.hakula.xyz";
  cdnBaseUrl = "https://b2.hakula.xyz";

  fixTimeoutsScript = ./fix-timeouts.js;

  mkBucket = suffix: {
    bucket_name = cfg.b2Bucket;
    base_url = "${cdnBaseUrl}/${cfg.b2Bucket}";
    prefix = "${suffix}/";
  };

  mkPrivateBucket = suffix: {
    bucket_name = cfg.b2Bucket;
    prefix = "${suffix}/";
  };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.services.peertube = {
    enable = lib.mkEnableOption "PeerTube video streaming platform";

    port = lib.mkOption {
      type = lib.types.port;
      default = 9000;
      description = "Port for PeerTube web interface";
    };

    b2Bucket = lib.mkOption {
      type = lib.types.str;
      example = "hakula";
      description = "Backblaze B2 bucket name for video storage";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkIf cfg.enable {
    # ----------------------------------------------------------------------------------------------
    # Secrets
    # ----------------------------------------------------------------------------------------------
    sops.secrets.peertube-b2-access-key-id = repoLib.secrets.mkSecret {
      name = "peertube/b2-access-key-id";
    };

    sops.secrets.peertube-b2-secret-access-key = repoLib.secrets.mkSecret {
      name = "peertube/b2-secret-access-key";
    };

    sops.secrets.peertube-secret = repoLib.secrets.mkSecret {
      name = "peertube/secret";
      owner = "peertube";
      group = "peertube";
      restartUnits = [ "peertube.service" ];
    };

    sops.templates."peertube.env" = {
      owner = "peertube";
      group = "peertube";
      restartUnits = [ "peertube.service" ];
      content = ''
        AWS_ACCESS_KEY_ID=${config.sops.placeholder.peertube-b2-access-key-id}
        AWS_SECRET_ACCESS_KEY=${config.sops.placeholder.peertube-b2-secret-access-key}
      '';
    };

    # ----------------------------------------------------------------------------------------------
    # PeerTube service
    # ----------------------------------------------------------------------------------------------
    services.peertube = {
      enable = true;

      localDomain = domain;
      listenHttp = cfg.port;
      listenWeb = 443;
      enableWebHttps = true;
      configureNginx = false; # handled by our nginx module

      database.createLocally = true;
      redis.createLocally = true;

      secrets.secretsFile = config.sops.secrets.peertube-secret.path;
      serviceEnvironmentFile = config.sops.templates."peertube.env".path;

      settings = {
        object_storage = {
          enabled = true;
          endpoint = backblaze.s3Endpoint;
          force_path_style = true;

          # B2 doesn't support ACL headers. The bucket stays private and is served via the
          # Cloudflare Worker CDN.
          upload_acl = {
            public = null;
            private = null;
          };

          avatars = mkBucket "avatars";
          cache = mkBucket "cache";
          captions = mkBucket "captions";
          original_video_files = mkBucket "original-video-files";
          redundancy = mkBucket "redundancy";
          # Private buckets omit base_url so PeerTube serves them via authenticated proxy or
          # presigned S3 URLs (unsigned CDN paths are blocked in b2-worker).
          staging = mkPrivateBucket "staging";
          storyboards = mkBucket "storyboards";
          streaming_playlists = mkBucket "streaming-playlists";
          thumbnails = mkBucket "thumbnails";
          torrents = mkBucket "torrents";
          uploads = mkBucket "uploads";
          user_exports = mkPrivateBucket "user-exports";
          web_videos = mkBucket "web-videos";
        };

        # Offloaded to MacBook via remote runner over Tailscale (v-direct.hakula.xyz is
        # Tailscale-only and bypasses Cloudflare to avoid upload size limits and timeouts). Remote
        # runners use hq-transcode.patch directly, so peertube-plugin-custom-transcoding-profile on
        # us-1 is redundant and can be removed on rollout:
        #
        #   peertube-runner server
        #   peertube-runner register \
        #     --url https://v-direct.hakula.xyz \
        #     --registration-token <token> \
        #     --runner-name macbook
        transcoding = {
          enabled = true;
          remote_runners.enabled = true;
        };

        defaults.p2p = {
          webapp.enabled = false;
          embed.enabled = false;
        };

        tracker.enabled = false;

        http_timeouts.request = "2 hours";
      };
    };

    # ----------------------------------------------------------------------------------------------
    # Systemd service
    # ----------------------------------------------------------------------------------------------
    systemd.services.peertube = lib.mkMerge [
      repoLib.systemd.restartUnit

      {
        # The upstream NixOS module sets HOME to the read-only Nix store package path, which breaks
        # pnpm (it tries to create $HOME/.local/ for its store).
        environment.HOME = lib.mkForce "/var/lib/peertube";

        # Preload script to fix Node.js headersTimeout (see fix-timeouts.js)
        environment.NODE_OPTIONS = "--require ${fixTimeoutsScript}";

        # PeerTube uses pnpm to install plugins, but the NixOS module only includes yarn in the
        # service PATH.
        path = [
          pkgs.pnpm
        ];

        # pnpm's libuv worker calls chown / fchownat when extracting packages. The upstream module
        # blocks these via SystemCallFilter, killing the process with SIGSYS. Safe to allow: the
        # non-root service user can only chown files it already owns.
        serviceConfig.SystemCallFilter = [
          "chown"
          "chown32"
          "fchownat"
        ];
      }
    ];

    systemd.services.postgresql = repoLib.systemd.restartUnit;
    systemd.services.redis-peertube = repoLib.systemd.restartUnit;
  };
}
