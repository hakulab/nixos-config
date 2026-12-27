# ==================================================================================================
# C/C++ Configuration
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  enableDevToolchains,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isLinux;
  cfg = config.hakula.cpp;
  keyValue = pkgs.formats.keyValue { };
in
{
  # ------------------------------------------------------------------------------------------------
  # Module options
  # ------------------------------------------------------------------------------------------------
  options.hakula.cpp = {
    ccacheSettings = lib.mkOption {
      inherit (keyValue) type;
      default = { };
      description = "ccache settings written to $XDG_CONFIG_HOME/ccache/ccache.conf";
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
        pkgs.llvmPackages.clang
        pkgs.llvmPackages.clang-tools
        pkgs.llvmPackages.lld
        pkgs.llvmPackages.lldb
        pkgs.cppcheck
        pkgs.ccache
        pkgs.cmake
        pkgs.neocmakelsp
        pkgs.gnumake
        pkgs.ninja
        pkgs.pkg-config
        pkgs.catch2
        pkgs.doxygen
      ]
      ++ lib.optionals isLinux [
        pkgs.mold
      ];

      # --------------------------------------------------------------------------------------------
      # Environment Variables
      # --------------------------------------------------------------------------------------------
      home.sessionVariables = {
        CMAKE_GENERATOR = "Ninja";
        CMAKE_EXPORT_COMPILE_COMMANDS = "ON";
      };

      # --------------------------------------------------------------------------------------------
      # ccache Settings
      # --------------------------------------------------------------------------------------------
      hakula.cpp.ccacheSettings = {
        max_size = lib.mkDefault "20G";
        compression = lib.mkDefault true;
      };
    })

    (lib.mkIf (cfg.ccacheSettings != { }) {
      # --------------------------------------------------------------------------------------------
      # ccache Configuration
      # --------------------------------------------------------------------------------------------
      xdg.configFile."ccache/ccache.conf".source = keyValue.generate "ccache.conf" cfg.ccacheSettings;
    })
  ];
}
