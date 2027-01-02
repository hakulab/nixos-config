#!/usr/bin/env nu

# ==================================================================================================
# Restic CLI Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  let env_keys = ($env.STUB_ENV_KEYS? | default "[]" | from json)
  let captured_env = (
    $env_keys
    | reduce --fold {} {|key, acc| $acc | insert $key ($env | get -o $key) }
  )

  {
    args: $args
    env: $captured_env
  }
  | to json --raw
  | $"($in)\n"
  | save --append $env.STUB_LOG

  if ($args | length) >= 2 and ($args | last 2) == ["cat" "config"] {
    let probe_stderr = ($env.STUB_PROBE_STDERR? | default "")
    if ($probe_stderr | is-not-empty) {
      print --stderr $probe_stderr
    }

    let probe_exit = ($env.STUB_PROBE_EXIT? | default "0" | into int)
    if $probe_exit != 0 {
      exit $probe_exit
    }
  }
}
