#!/usr/bin/env nu

# ==================================================================================================
# gcloud Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  {
    command: "gcloud"
    args: $args
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  let rc = ($env.STUB_GCLOUD_EXIT? | default "0" | into int)
  if $rc != 0 {
    exit $rc
  }
}
