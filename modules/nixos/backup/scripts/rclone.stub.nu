#!/usr/bin/env nu

# ==================================================================================================
# Rclone CLI Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  let subcommand = ($args | get -o 0 | default "")

  {
    subcommand: $subcommand
    args: $args
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  if $subcommand == "obscure" {
    let secret = (^cat | str trim)
    print $"obscured:($secret)"
    return
  }

  if $subcommand == "lsf" {
    let dirs = ($env.STUB_ARCHIVE_DIRS? | default "")
    if ($dirs | is-not-empty) {
      print $dirs
    }
  }
}
