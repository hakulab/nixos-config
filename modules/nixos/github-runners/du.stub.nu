#!/usr/bin/env nu

# ==================================================================================================
# du Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  let target = ($args | last)
  let sizes = (open $env.STUB_DU_MAP_FILE)
  let name = ($target | path basename)
  let entry = ($sizes | get -o $name)

  if $entry == null or $entry == "fail" {
    print --stderr $"du: cannot access '($target)': No such file or directory"
    exit 1
  }

  print $"($entry)\t($target)"
}
