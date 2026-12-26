# ==================================================================================================
# Darwin (macOS) Environment
# ==================================================================================================

{
  config,
  pkgs,
  lib,
  ...
}:

let
  spotlightExcludedDirs = [
    ".cache"
    ".cargo"
    ".claude"
    ".codex"
    ".gemini"
    ".grok"
    ".local/share"
    ".local/state"
    ".npm"
    ".omp"
    ".t3"
    "go"
  ];
in
lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
  # ------------------------------------------------------------------------------------------------
  # Environment Variables (macOS)
  # ------------------------------------------------------------------------------------------------
  home.sessionVariables = { };

  # ------------------------------------------------------------------------------------------------
  # PATH additions (macOS)
  # ------------------------------------------------------------------------------------------------
  home.sessionPath = [
    "/Applications/Docker.app/Contents/Resources/bin"
    "/opt/homebrew/bin"
  ];

  # ------------------------------------------------------------------------------------------------
  # Cargo Configuration (macOS)
  # ------------------------------------------------------------------------------------------------
  # Use the system linker to avoid SDK mismatch between Nix's cc wrapper (apple-sdk sysroot) and the
  # Rust stdlib (system Xcode SDK).
  home.file.".cargo/config.toml".text = ''
    [target.aarch64-apple-darwin]
    linker = "/usr/bin/cc"
  '';

  # ------------------------------------------------------------------------------------------------
  # Spotlight Exclusions (macOS)
  # ------------------------------------------------------------------------------------------------
  # Create regular `.metadata_never_index` markers in existing high-churn cache and AI harness
  # directories so Spotlight skips indexing them without requiring root edits to `.Spotlight-V100`.
  home.activation.spotlightNeverIndex = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    for rel in ${lib.escapeShellArgs spotlightExcludedDirs}; do
      dir="${config.home.homeDirectory}/$rel"
      if [ -d "$dir" ] && [ ! -e "$dir/.metadata_never_index" ]; then
        run touch "$dir/.metadata_never_index"
      fi
    done
  '';

  # ------------------------------------------------------------------------------------------------
  # Shell Configuration (macOS)
  # ------------------------------------------------------------------------------------------------
  programs.zsh.initContent = lib.mkAfter ''
    # ----------------------------------------------------------------------------------------------
    # Homebrew Environment
    # ----------------------------------------------------------------------------------------------
    if [[ -x /opt/homebrew/bin/brew ]]; then
      eval "$(/opt/homebrew/bin/brew shellenv)"
    fi
  '';
}
