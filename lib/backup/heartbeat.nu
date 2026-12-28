#!/usr/bin/env nu

# ==================================================================================================
# Backup Heartbeat Reporter
# ==================================================================================================

# Report backup success or failure to a Better Stack heartbeat URL.
def main [
  --url-file: path # Path to the file containing the heartbeat URL
  --failed # Report failure and attach diagnostic output
  --stdin # Read failure diagnostics from standard input instead of journalctl
] {
  if $stdin and not $failed {
    error make {msg: "--stdin requires --failed"}
  }

  let base_url = (open --raw $url_file | decode utf-8 | str trim)
  let url = if $failed { $"($base_url)/fail" } else { $base_url }

  let cfg = (mktemp --tmpdir "backup-heartbeat.XXXXXXXXXX")

  try {
    ^chmod 600 $cfg
    $'url = "($url)"(char nl)' | save --force $cfg

    if $failed {
      let payload = if $stdin {
        ^cat | into binary | bytes at ..<20000
      } else {
        let invocation_id = ($env.MONITOR_INVOCATION_ID? | default "")

        # init.scope mirrors -u's PID 1 match.
        let journal = (
          ^journalctl
            $"_SYSTEMD_INVOCATION_ID=($invocation_id)"
            "+"
            $"INVOCATION_ID=($invocation_id)"
            "_SYSTEMD_CGROUP=/init.scope"
            -n 100
            --no-pager
          | complete
        )

        $"($journal.stdout)($journal.stderr)"
        | into binary
        | bytes at ..<20000
      }

      (
        $payload
        | ^curl
          -fsSL
          --connect-timeout 10
          --max-time 30
          --output "/dev/null"
          --request "POST"
          --config $cfg
          --data-binary "@-"
      )
    } else {
      (
        ^curl
          -fsSL
          --connect-timeout 10
          --max-time 30
          --output "/dev/null"
          --request "POST"
          --config $cfg
      )
    }
  } catch {|error|
    rm -f $cfg
    error make $error
  }

  rm -f $cfg
}
