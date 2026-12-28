# ==================================================================================================
# Spotlight and Time Machine Exclusions
# ==================================================================================================

{
  config,
  lib,
  ...
}:

let
  esc = lib.escapeShellArg;

  userName = config.hakula.user.name;
  userGroup = config.hakula.user.group;
  homeDir = config.users.users.${userName}.home;

  sharedDirs = [
    ".agent-browser"
    ".cache"
    ".cargo"
    ".cursor/extensions"
    ".cursor-server"
    ".docker/buildx"
    ".docker/scout"
    ".local/share/fnm"
    ".local/share/pnpm"
    ".local/share/uv"
    ".npm"
    "go"
    "Library/Containers/com.docker.docker"
    "Library/Developer"
  ];

  # Keep `.local/share` Spotlight-only so Time Machine still backs up user datasets stored there,
  # while rebuildable toolchain caches (`fnm`, `pnpm`, `uv`) are excluded via `sharedDirs`.
  spotlightOnlyDirs = [
    ".claude"
    ".codex"
    ".cursor"
    ".gemini"
    ".grok"
    ".local/share"
    ".local/state"
    ".omp"
    ".t3"
  ];

  spotlightDirs = sharedDirs ++ spotlightOnlyDirs;
  timeMachinePaths = map (rel: "${homeDir}/${rel}") sharedDirs;
in
{
  system.activationScripts.postActivation.text = lib.mkAfter ''
    for rel in ${lib.escapeShellArgs spotlightDirs}; do
      dir=${esc homeDir}/"$rel"
      if [ -d "$dir" ] && [ ! -e "$dir/.metadata_never_index" ]; then
        install -m0644 \
          -o ${esc userName} \
          -g ${esc userGroup} \
          /dev/null \
          "$dir/.metadata_never_index"
      fi
    done

    # Fixed-path exclusions (`-p`) persist across directory recreation and apply before creation.
    if ! /usr/bin/tmutil addexclusion -p ${lib.escapeShellArgs timeMachinePaths}; then
      printf >&2 \
        'warning: failed to configure Time Machine exclusions (Full Disk Access required)\n'
    fi
  '';
}
