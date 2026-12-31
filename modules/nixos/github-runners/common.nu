# ==================================================================================================
# Shared Runner Disk Helpers
# ==================================================================================================

# Return directory size in MiB, or null when du fails.
export def dir-size-mb [dir: path]: nothing -> oneof<int, nothing> {
  let result = (^du -sm -- $dir | complete)
  if $result.exit_code != 0 {
    return null
  }

  let field = (
    $result.stdout
    | str trim
    | split row --regex '\s+'
    | get -o 0
    | default ""
  )
  if ($field | is-empty) {
    return null
  }

  try {
    $field | into int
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

  let digits = (
    $result.stdout
    | lines
    | last
    | default ""
    | str replace --all --regex '[^0-9]' ""
  )
  if ($digits | is-empty) {
    return null
  }

  try {
    $digits | into int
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
        -exec chmod u+rwx -- "{}" ";"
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

# Measure dir size, clear its contents, and log the reclaimed size.
export def clear-dir-and-log [
  dir: path
  log_fn: closure
]: nothing -> nothing {
  let size_mb = (dir-size-mb $dir)
  clear-dir-contents $dir $log_fn
  let suffix = if $size_mb != null {
    $" \(reclaimed ~($size_mb) MiB\)"
  } else {
    ""
  }
  do $log_fn $"Cleared ($dir)($suffix)"
}

# Expand child strictly and return it only when strictly contained inside parent.
export def resolve-contained-path [
  parent: path
  child: path
]: nothing -> oneof<string, nothing> {
  let real_parent = (
    try {
      $parent | path expand --strict
    } catch {
      return null
    }
  )

  let real_child = (
    try {
      $child | path expand --strict
    } catch {
      return null
    }
  )

  let prefix = $"($real_parent | str trim --right --char '/')/"
  if $real_child != $real_parent and ($real_child | str starts-with $prefix) {
    $real_child
  } else {
    null
  }
}
