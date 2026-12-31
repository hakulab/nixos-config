#!/usr/bin/env nu

# ==================================================================================================
# systemctl Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  let rc = ($env.STUB_SYSTEMCTL_EXIT? | default "0" | into int)
  if $rc != 0 {
    print --stderr "systemctl failed"
    exit $rc
  }

  let map_file = ($env.STUB_CGROUP_MAP_FILE? | default "")
  if ($map_file | is-empty) or not ($map_file | path exists) {
    return
  }

  let unit = ($args | get -o 1 | default "")
  let cgroup = (open $map_file | get -o $unit | default "")
  print $cgroup
}
