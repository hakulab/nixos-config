#!/usr/bin/env nu

# ==================================================================================================
# nix Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  {
    command: "nix"
    args: $args
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  let rc = ($env.STUB_NIX_EXIT? | default "0" | into int)
  if $rc != 0 {
    exit $rc
  }
}
