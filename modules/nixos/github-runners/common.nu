# ==================================================================================================
# Shared Runner Disk Helpers
# ==================================================================================================

# Return directory size in MiB, or null when du fails.
export def dir-size-mb [dir: path]: nothing -> oneof<int, nothing> {
  let result = (^du -sm -- $dir | complete)
  if $result.exit_code != 0 {
    return null
  }

  try {
    $result.stdout
    | str trim
    | split row --regex '\s+'
    | first
    | into int
  } catch {
    null
  }
}

# Return filesystem usage percentage (0-100) for target, or null when df fails.
export def disk-usage-pct [target: path]: nothing -> oneof<int, nothing> {
  let result = (^df --output=pcent -- $target | complete)
  if $result.exit_code != 0 {
    return null
  }

  try {
    $result.stdout
    | lines
    | last
    | str replace --all --regex '[^0-9]' ""
    | into int
  } catch {
    null
  }
}

def is-root []: nothing -> bool {
  let result = (^id -u | complete)
  $result.exit_code == 0 and ($result.stdout | str trim) == "0"
}

# Delete all entries inside dir while preserving dir itself and its ownership.
export def clear-dir-contents [
  dir: path
  on_warn: closure
]: nothing -> nothing {
  if not (is-root) {
    (
      ^find $dir
        -mindepth 1
        -type d
        ! -perm -u+rwx
        -exec chmod u+rwx -- "{}" "+"
      | complete
      | ignore
    )
  }

  let result = (
    ^find $dir
      -mindepth 1
      -delete
    | complete
  )
  if $result.exit_code != 0 {
    do $on_warn $"Warning: partial failure clearing ($dir)"
  }
}
