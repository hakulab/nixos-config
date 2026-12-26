#!/usr/bin/env nu

# ==================================================================================================
# mas Stub
# ==================================================================================================
# Stands in for `mas` in mas-wrapper tests. Records each invocation to `STUB_LOG` and replays
# canned stdout and exit status from environment variables.
# ==================================================================================================

def --wrapped main [...args: string] {
  if "STUB_LOG" in $env {
    {
      args: $args
      mas_no_auto_index: ($env.MAS_NO_AUTO_INDEX? | default null)
    }
    | to json --raw
    | $"($in)\n"
    | save --append $env.STUB_LOG
  }

  if "STUB_STDOUT" in $env {
    print --no-newline $env.STUB_STDOUT
  }
  exit ($env.STUB_STATUS? | default "0" | into int)
}
