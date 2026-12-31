#!/usr/bin/env nu

# ==================================================================================================
# ssh Stub
# ==================================================================================================

# Untyped rest parameter because Nushell parses bare "true" in script args as bool.
def --wrapped main [...args] {
  let attempt = ((open --raw $env.STUB_SSH_COUNT_FILE | str trim | into int) + 1)
  $attempt | into string | save --force --raw $env.STUB_SSH_COUNT_FILE

  {
    command: "ssh"
    args: ($args | each { into string })
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  let failures = ($env.STUB_SSH_FAILURES? | default "0" | into int)
  if $attempt <= $failures {
    exit 255
  }
}
