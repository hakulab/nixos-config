#!/usr/bin/env nu

# ==================================================================================================
# nh Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  {
    command: "nh"
    cwd: ($env.PWD | path expand --strict)
    args: $args
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  let rc = ($env.STUB_NH_EXIT? | default "0" | into int)
  if $rc != 0 {
    exit $rc
  }
}
