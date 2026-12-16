#!/usr/bin/env nu

# ==================================================================================================
# Imapsync CLI Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  {args: $args}
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  let fail_user = ($env.STUB_FAIL_USER? | default "")
  if ($fail_user | is-not-empty) and ($fail_user in $args) {
    print -e $"Simulated imapsync failure for ($fail_user)"
    exit 1
  }
}
