#!/usr/bin/env nu

# ==================================================================================================
# curl Stub
# ==================================================================================================
# Records arguments, config file contents, and optional POST body for heartbeat tests.
# ==================================================================================================

def --wrapped main [...args: string] {
  let cfg_idx = ($args | enumerate | where item == "--config" | get -o 0.index)
  let cfg_content = if $cfg_idx != null {
    open --raw ($args | get ($cfg_idx + 1)) | decode utf-8
  } else {
    ""
  }
  let body = if "--data-binary" in $args {
    ^cat | into binary | decode utf-8
  } else {
    ""
  }

  let entry = {
    args: $args
    config: $cfg_content
    body: $body
  }
  $"($entry | to json --raw)(char nl)" | save --append $env.STUB_LOG

  exit ($env.STUB_CURL_STATUS? | default "0" | into int)
}
