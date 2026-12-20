#!/usr/bin/env nu

# ==================================================================================================
# Colmena Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  {
    command: "colmena"
    cwd: ($env.PWD | path expand --strict)
    args: $args
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG
}
