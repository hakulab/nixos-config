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
    "Library/Containers/com.docker.docker"
    "Library/Developer"
    "go"
  ];

  # Keep `.local/share` Spotlight-only so Time Machine still backs up user datasets stored there,
  # while rebuildable toolchain caches (`fnm`, `pnpm`, `uv`) are excluded via `sharedDirs`.
  spotlightOnlyDirs = [
    ".claude"
    ".codex"
    ".gemini"
    ".grok"
    ".local/share"
    ".local/state"
    ".omp"
    ".t3"
  ];

  spotlightDirs = sharedDirs ++ spotlightOnlyDirs;
  timeMachineDirs = sharedDirs;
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
    for rel in ${lib.escapeShellArgs timeMachineDirs}; do
      /usr/bin/tmutil addexclusion -p ${esc homeDir}/"$rel"
    done
  '';
}
