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
}
