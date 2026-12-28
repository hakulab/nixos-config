#!/usr/bin/env nu

# ==================================================================================================
# tmux Stub
# ==================================================================================================
# Stands in for tmux in the task-name tests.
# ==================================================================================================

def --wrapped main [...args: string] {
  {args: $args}
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  if "display-message" in $args {
    let fmt = ($args | last)
    if ($fmt == "#{session_name}") or ($fmt == "#{window_name}") {
      print $env.STUB_AFTER
    } else if ($env.STUB_INSPECT_FAIL? == "1") {
      exit 1
    } else {
      print $env.STUB_INSPECT
    }
  }
}
