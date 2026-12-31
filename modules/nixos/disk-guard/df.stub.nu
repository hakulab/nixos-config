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

  let avail = ($env.STUB_DF_AVAIL? | default "100000000000")
  print $"Avail\n($avail)"
}
