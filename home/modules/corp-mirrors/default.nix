# ==================================================================================================
# Corp Mirror Configuration
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  corpHosts,
  ...
}:

let
  inherit (corpHosts) artifactoryUrl githubMirrorUrl harbor;

  cfg = config.hakula.corp-mirrors;

  toml = pkgs.formats.toml { };

  # ------------------------------------------------------------------------------------------------
  # Python Development
  # ------------------------------------------------------------------------------------------------
  pypiMirror = "${artifactoryUrl}/api/pypi/mirrors-pypi/simple";
  pypiExtraIndexes = [
    "${artifactoryUrl}/api/pypi/hpc-pypi/simple"
  ];

  # ------------------------------------------------------------------------------------------------
  # Containers
  # ------------------------------------------------------------------------------------------------
  ociMirrors = [
    "docker.io"
    "gcr.io"
    "ghcr.io"
    "mcr.microsoft.com"
    "nvcr.io"
    "quay.io"
    "registry.k8s.io"
  ];

  registries =
    map (registry: {
      prefix = registry;
      location = registry;
      mirror = [
        {
          prefix = registry;
          location = "${harbor}/${registry}";
        }
      ];
    }) ociMirrors
    ++ [
      {
        prefix = harbor;
        location = harbor;
      }
    ];
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.corp-mirrors = {
    enable = lib.mkEnableOption "every corp mirror, for a host without public internet access";

    uvIndexes = {
      enable = lib.mkEnableOption "only uv's corp indexes, for a host that reaches pypi.org";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      # --------------------------------------------------------------------------------------------
      # Go Development
      # --------------------------------------------------------------------------------------------
      programs.go.env.GOPROXY = "${artifactoryUrl}/api/go/mirrors-golang";

      # --------------------------------------------------------------------------------------------
      # Node.js Development
      # --------------------------------------------------------------------------------------------
      programs.npm.settings.registry = "${artifactoryUrl}/api/npm/npm/";

      # --------------------------------------------------------------------------------------------
      # Python Development
      # --------------------------------------------------------------------------------------------
      hakula.python.pipSettings.global = {
        index-url = pypiMirror;
        extra-index-url = pypiExtraIndexes;
      };

      programs.uv.settings.python-install-mirror = "${githubMirrorUrl}/astral-sh/python-build-standalone/releases/download";

      # --------------------------------------------------------------------------------------------
      # Rust Development
      # --------------------------------------------------------------------------------------------
      hakula.rust.cargoSettings.source = {
        crates-io.replace-with = "corp";
        corp.registry = "sparse+${artifactoryUrl}/api/cargo/mirrors-cargo-crates/index/";
      };

      # --------------------------------------------------------------------------------------------
      # Containers
      # --------------------------------------------------------------------------------------------
      xdg.configFile."containers/registries.conf".source = toml.generate "registries.conf" {
        unqualified-search-registries = [ "docker.io" ];
        registry = registries;
      };

      # --------------------------------------------------------------------------------------------
      # Playwright
      # --------------------------------------------------------------------------------------------
      home.sessionVariables.PLAYWRIGHT_DOWNLOAD_HOST = "${artifactoryUrl}/mirrors-generic-playwright";

      # --------------------------------------------------------------------------------------------
      # GitHub
      # --------------------------------------------------------------------------------------------
      programs.git.settings.url."${githubMirrorUrl}/".insteadOf = "https://github.com/";
    })

    (lib.mkIf (cfg.enable || cfg.uvIndexes.enable) {
      # --------------------------------------------------------------------------------------------
      # Python Development
      # --------------------------------------------------------------------------------------------
      # On hosts that reach pypi.org, the mirror is explicit so corp locks validate while pypi.org
      # stays the default, and first-match falls through when the HPC index misses a package.
      programs.uv.settings = {
        index = [
          (
            {
              name = "corp";
              url = pypiMirror;
            }
            // (if cfg.enable then { default = true; } else { explicit = true; })
          )
        ]
        ++ map (url: { inherit url; }) pypiExtraIndexes;
      }
      // lib.optionalAttrs (!cfg.enable) { index-strategy = "unsafe-first-match"; };
    })
  ];
}
