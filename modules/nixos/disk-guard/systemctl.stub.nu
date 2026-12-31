#!/usr/bin/env nu

# ==================================================================================================
# systemctl Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  {
    command: "systemctl"
    args: $args
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  let rc = ($env.STUB_SYSTEMCTL_EXIT? | default "0" | into int)
  if $rc != 0 {
    print --stderr "systemctl failed"
    exit $rc
  }
}
