# ==================================================================================================
# Environment File Loader
# ==================================================================================================

# Parse a KEY=VALUE environment file into a record.
export def load-env-file [
  file: path # Path to the environment file
]: nothing -> record {
  let raw = try {
    open --raw $file | into string
  } catch {
    error make {msg: $"Failed to read environment file: ($file)"}
  }

  if ($raw | str trim | is-empty) {
    error make {msg: $"Environment file is empty: ($file)"}
  }

  mut vars = {}
  for line in ($raw | lines) {
    let trimmed = ($line | str trim)
    if ($trimmed | is-empty) or ($trimmed | str starts-with "#") {
      continue
    }

    let parts = ($trimmed | split row --number 2 "=")
    if ($parts | length) != 2 or ($parts.0 | str trim | is-empty) {
      error make {msg: $"Malformed line in environment file: ($file)"}
    }

    let key = ($parts.0 | str trim)
    let raw_val = $parts.1
    let quoted = (
      (($raw_val | str starts-with '"') and ($raw_val | str ends-with '"'))
      or (($raw_val | str starts-with "'") and ($raw_val | str ends-with "'"))
    )
    let val = if $quoted and ($raw_val | str length) >= 2 {
      $raw_val | str substring 1..<-1
    } else {
      $raw_val
    }

    $vars = ($vars | upsert $key $val)
  }

  $vars
}
