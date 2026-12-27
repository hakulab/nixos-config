# ==================================================================================================
# Nix-LD (Unpatched Linux Binaries)
# ==================================================================================================

{
  pkgs,
  ...
}:

{
  # ------------------------------------------------------------------------------------------------
  # Module config
  # ------------------------------------------------------------------------------------------------
  config.programs.nix-ld = {
    enable = true;
    libraries =
      with pkgs;
      [
        curl
        glib
        glibc
        icu
        libkrb5
        libsecret
        libunwind
        libuuid
        openssl
        stdenv.cc.cc.lib
        util-linux
        zlib
      ]
      # Project-local Playwright versions may still download their own Chromium. The managed
      # browser tools carry these libraries in their Nix closure.
      ++ [
        alsa-lib
        at-spi2-atk
        at-spi2-core
        atk
        cairo
        cups
        dbus
        expat
        fontconfig
        freetype
        gtk3
        libdrm
        libgbm
        libx11
        libxcb
        libxcomposite
        libxcursor
        libxdamage
        libxext
        libxfixes
        libxi
        libxkbcommon
        libxrandr
        libxrender
        libxscrnsaver
        libxtst
        mesa
        nspr
        nss
        pango
      ];
  };
}
