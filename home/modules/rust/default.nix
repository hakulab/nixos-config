# ==================================================================================================
# Rust and Cargo Configuration
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  enableDevToolchains,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux;
  cfg = config.hakula.rust;
  toml = pkgs.formats.toml { };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.rust = {
    cargoSettings = lib.mkOption {
      inherit (toml) type;
      default = { };
      description = "Cargo settings written to ~/.cargo/config.toml";
    };
  };

  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config = lib.mkMerge [
    (lib.mkIf enableDevToolchains {
      # --------------------------------------------------------------------------------------------
      # Packages
      # --------------------------------------------------------------------------------------------
      home.packages = [
        pkgs.rustToolchain
        pkgs.cargo-llvm-cov
        pkgs.sccache
      ]
      ++ lib.optionals isLinux [
        pkgs.mold
      ];

      # --------------------------------------------------------------------------------------------
      # Environment Variables
      # --------------------------------------------------------------------------------------------
      home.sessionVariables = {
        CARGO_HOME = "$HOME/.cargo";
        SCCACHE_DIR = "${config.xdg.cacheHome}/sccache";
        SCCACHE_CACHE_SIZE = lib.mkDefault "20G";
      };

      # --------------------------------------------------------------------------------------------
      # PATH Additions
      # --------------------------------------------------------------------------------------------
      home.sessionPath = [
        "$HOME/.cargo/bin"
      ];

      # --------------------------------------------------------------------------------------------
      # Cargo Settings
      # --------------------------------------------------------------------------------------------
      hakula.rust.cargoSettings = {
        build.rustc-wrapper = lib.getExe pkgs.sccache;
      }
      // lib.optionalAttrs isLinux {
        target.x86_64-unknown-linux-gnu = {
          linker = lib.getExe pkgs.llvmPackages.clang;
          rustflags = [
            "-C"
            "link-arg=-fuse-ld=${lib.getExe pkgs.mold}"
          ];
        };
      }
      // lib.optionalAttrs isDarwin {
        # Use the system linker to avoid SDK mismatch between Nix's cc wrapper (apple-sdk sysroot)
        # and the Rust stdlib (system Xcode SDK).
        target.aarch64-apple-darwin = {
          linker = "/usr/bin/cc";
        };
      };
    })

    (lib.mkIf (cfg.cargoSettings != { }) {
      # --------------------------------------------------------------------------------------------
      # Cargo Configuration
      # --------------------------------------------------------------------------------------------
      home.file.".cargo/config.toml".source = toml.generate "cargo-config.toml" cfg.cargoSettings;
    })
  ];
}
