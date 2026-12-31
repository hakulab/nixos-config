#!/usr/bin/env nu

# ==================================================================================================
# df Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  let rc = ($env.STUB_DF_EXIT? | default "0" | into int)
  if $rc != 0 {
    print --stderr "df failed"
    exit $rc
  }

  let pct = ($env.STUB_DF_PCT? | default "40")
  print $"Use%\n  ($pct)%"
}
