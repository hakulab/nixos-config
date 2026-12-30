#!/usr/bin/env nu

# ==================================================================================================
# loginctl Stub
# ==================================================================================================

def --wrapped main [...args: string] {
  let rc = ($env.STUB_LOGINCTL_EXIT? | default "0" | into int)
  if $rc != 0 {
    print --stderr "loginctl failed"
    exit $rc
  }

  let sessions = (open --raw $env.STUB_SESSIONS_FILE | from json)
  if $args.0 == "list-sessions" {
    for s in $sessions {
      print $"($s.id) 1000 hakula seat0"
    }
  } else if $args.0 == "show-session" {
    let found = ($sessions | where id == $args.1)
    if ($found | is-not-empty) {
      print $"Class=($found.0.class)"
      print $"State=($found.0.state)"
    }
  }
}
