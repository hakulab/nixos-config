#!/usr/bin/env nu

# ==================================================================================================
# Post-Switch Hook Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  {
    command: "post-switch-hook"
    args: $args
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG
}
