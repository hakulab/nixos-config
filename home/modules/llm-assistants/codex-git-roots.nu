#!/usr/bin/env nu

# ==================================================================================================
# Codex Git Writable Roots
# ==================================================================================================

# Print the writable roots for staging and committing in a linked Git worktree.
def main [] {
  try {
    let paths = (
      ^git rev-parse
        --path-format=absolute
        --show-toplevel
        --git-dir
        --git-common-dir
        err> /dev/null
      | lines
    )
    if ($paths | length) != 3 { return }

    let pointer = ($paths.0 | path join ".git")
    let private = $paths.1
    let common = $paths.2
    if (
      ($pointer | path type) != "file"
      or ($common | path basename) != ".git"
      or ($private | path dirname) != ($common | path join "worktrees")
    ) { return }

    let forward = (open --raw $pointer | str trim --right)
    let reverse = (open --raw ($private | path join "gitdir") | str trim --right)
    if not ($forward | str starts-with "gitdir: ") { return }
    let target = ($forward | str replace "gitdir: " "")
    if (
      ($paths.0 | path join $target | path expand --strict) != $private
      or ($private | path join $reverse | path expand --strict) != $pointer
    ) { return }

    # Codex protects the directory behind the .git pointer even under a writable parent.
    let dirs = [
      $private
      ($common | path join "objects")
      ($common | path join "refs/heads")
      ($common | path join "logs/refs/heads")
    ]
    let lock = ($common | path join "packed-refs.lock")
    if ($dirs | path expand --strict) != $dirs or ($lock | path type) == "symlink" { return }

    $dirs | append $lock | to json --raw
  }
}
