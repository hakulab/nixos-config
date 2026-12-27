#!/usr/bin/env nu

# ==================================================================================================
# Mbsync CLI Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  {args: $args}
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  let capture = ($env.STUB_CAPTURE_CONFIG? | default "")
  if ($capture | is-not-empty) {
    let idx = ($args | enumerate | where item == "-c" | get -o 0.index)
    if $idx != null {
      let conf_path = ($args | get ($idx + 1))
      open --raw $conf_path | save --force $capture
    }
  }

  if ($env.STUB_FAIL_MBSYNC? | default "") == "1" {
    print -e "simulated mbsync failure"
    exit 1
  }
}
