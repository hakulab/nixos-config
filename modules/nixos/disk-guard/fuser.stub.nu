#!/usr/bin/env nu

# ==================================================================================================
# fuser Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  let target = ($args | last)
  let active = (open $env.STUB_FUSER_PATHS_FILE)
  if $target in $active {
    print "1234"
    exit 0
  }

  exit 1
}
