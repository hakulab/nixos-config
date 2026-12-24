#!/usr/bin/env nu

# ==================================================================================================
# curl Stub
# ==================================================================================================
# Records arguments and optional config contents for HTTP heartbeat tests.
# ==================================================================================================

def --wrapped main [...args: string] {
  let cfg_idx = ($args | enumerate | where item == "--config" | get -o 0.index)
  let cfg_content = if $cfg_idx != null {
    let cfg_arg = ($args | get ($cfg_idx + 1))
    if $cfg_arg == "-" {
      ^cat | into binary | decode utf-8
    } else {
      open --raw $cfg_arg | decode utf-8
    }
  } else {
    ""
  }

  let entry = {
    args: $args
    config: $cfg_content
  }
  $"($entry | to json --raw)(char nl)" | save --append $env.STUB_LOG

  if "--config" in $args {
    exit ($env.STUB_PING_STATUS? | default "0" | into int)
  } else {
    exit ($env.STUB_HEALTH_STATUS? | default "0" | into int)
  }
}
