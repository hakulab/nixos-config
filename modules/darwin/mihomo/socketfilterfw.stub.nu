#!/usr/bin/env nu

# ==================================================================================================
# socketfilterfw Stub
# ==================================================================================================
# Stands in for macOS socketfilterfw in allow-firewall tests. Records each invocation to `STUB_LOG`
# and replays canned `--listapps` output or exit statuses from environment variables.
# ==================================================================================================

def --wrapped main [...args: string] {
  if "STUB_LOG" in $env {
    {args: $args}
    | to json --raw
    | $"($in)\n"
    | save --append $env.STUB_LOG
  }

  let flag = ($args | get -o 0 | default "")
  if $flag == "--listapps" {
    if "STUB_LISTAPPS_STDOUT" in $env {
      print --no-newline $env.STUB_LISTAPPS_STDOUT
    }
    if "STUB_LISTAPPS_STDERR" in $env {
      print --stderr --no-newline $env.STUB_LISTAPPS_STDERR
    }
    exit ($env.STUB_LISTAPPS_STATUS? | default "0" | into int)
  }

  if "STUB_FAIL_FLAG" in $env and $flag == $env.STUB_FAIL_FLAG {
    if "STUB_FAIL_STDOUT" in $env {
      print --no-newline $env.STUB_FAIL_STDOUT
    }
    if "STUB_FAIL_STDERR" in $env {
      print --stderr --no-newline $env.STUB_FAIL_STDERR
    }
    exit ($env.STUB_FAIL_STATUS? | default "1" | into int)
  }
}
