#!/usr/bin/env nu

# ==================================================================================================
# ps Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  let rc = ($env.STUB_PS_EXIT? | default "0" | into int)
  if $rc != 0 {
    print --stderr "ps failed"
    exit $rc
  }

  open --raw $env.STUB_PS_FILE | print --no-newline
}
