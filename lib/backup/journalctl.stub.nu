#!/usr/bin/env nu

# ==================================================================================================
# journalctl Stub
# ==================================================================================================
# Emits canned journal output for heartbeat failure tests.
# ==================================================================================================

def --wrapped main [...args: string] {
  print --no-newline ($env.STUB_JOURNAL_STDOUT? | default "")
  let stderr = ($env.STUB_JOURNAL_STDERR? | default "")
  if ($stderr | is-not-empty) {
    print --stderr --no-newline $stderr
  }
  exit ($env.STUB_JOURNAL_STATUS? | default "0" | into int)
}
