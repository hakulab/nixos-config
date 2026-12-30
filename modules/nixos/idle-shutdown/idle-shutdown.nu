#!/usr/bin/env nu

# ==================================================================================================
# Idle Auto-Shutdown Checker
# ==================================================================================================

def read-uptime-seconds [uptime_file: path]: nothing -> float {
  open --raw $uptime_file
  | into string
  | str trim
  | split row --regex '\s+'
  | first
  | into float
}

def read-processes []: nothing -> table {
  let result = (^ps -eo pid=,ppid=,comm=,args= | complete)
  if $result.exit_code != 0 {
    error make {msg: $"Failed to inspect processes: ($result.stderr | str trim)"}
  }

  $result.stdout
  | lines
  | where {|line| ($line | str trim | is-not-empty) }
  | each {|line|
    let parsed = (
      $line
      | parse --regex '^\s*(?<pid>\d+)\s+(?<ppid>\d+)\s+(?<comm>\S+)\s+(?<args>.*)$'
    )
    if ($parsed | is-empty) {
      null
    } else {
      let row = $parsed.0
      {
        pid: ($row.pid | into int)
        ppid: ($row.ppid | into int)
        comm: $row.comm
        args: $row.args
      }
    }
  }
  | compact
}

def has-active-logind-session []: nothing -> bool {
  let list_result = (^loginctl list-sessions --no-legend | complete)
  if $list_result.exit_code != 0 {
    return false
  }

  let session_ids = (
    $list_result.stdout
    | lines
    | where {|line| ($line | str trim | is-not-empty) }
    | each {|line| $line | str trim | split row --regex '\s+' | first }
  )

  for session_id in $session_ids {
    let show_result = (
      ^loginctl show-session $session_id
        -p Class
        -p State
      | complete
    )
    if $show_result.exit_code != 0 {
      continue
    }

    let props = ($show_result.stdout | lines | each { str trim })
    if ("Class=user" in $props) and ("State=active" in $props) {
      return true
    }
  }

  false
}

def collect-busy-reasons []: nothing -> list<string> {
  let processes = (read-processes)
  mut reasons: list<string> = []

  if ($processes | any {|p| $p.comm == "Runner.Worker" }) {
    $reasons = ($reasons | append "Runner.Worker")
  }

  # Match authenticated sshd / sshd-session worker processes (`sshd-session: user@pts/0`),
  # excluding listeners and pre-auth children (`[accepted]`, `[net]`, `[priv]`).
  if ($processes | any {|p| $p.args =~ '^sshd(?:-session)?: [^\[\s]+@' }) {
    $reasons = ($reasons | append "ssh-session")
  }

  if (has-active-logind-session) {
    $reasons = ($reasons | append "logind-session")
  }

  let nix_daemon_ids = (
    $processes
    | where {|p|
      $p.comm == "nix-daemon" or (
        $p.comm == "nix" and ($p.args | split row --regex '\s+' | any {|a| $a == "--daemon" })
      )
    }
    | get pid
  )
  if ($nix_daemon_ids | is-not-empty) and ($processes | any {|p| $p.ppid in $nix_daemon_ids }) {
    $reasons = ($reasons | append "nix-daemon-child")
  }

  if ($processes | any {|p| $p.comm in ["cargo" "rustc"] }) {
    $reasons = ($reasons | append "rust-build")
  }

  $reasons
}

def read-idle-since [state_file: path]: nothing -> oneof<int, nothing> {
  if not ($state_file | path exists) {
    return null
  }

  try {
    open --raw $state_file
    | into string
    | str trim
    | into int
  } catch {
    null
  }
}

# Power off the host once it has been continuously idle past the configured threshold.
def main [
  --min-uptime-seconds: int = 900 # Minimum uptime in seconds before shutdown can trigger
  --idle-seconds: int = 1800 # Continuous idle duration in seconds before powering off
  --state-file: path = "/run/idle-shutdown/since" # File storing Unix timestamp when idle began
  --uptime-file: path = "/proc/uptime" # Path to the uptime file
  --now: int = -1 # Current Unix timestamp in seconds (negative uses current clock)
] {
  let now_seconds = if $now < 0 {
    date now | format date "%s" | into int
  } else {
    $now
  }

  let uptime = (read-uptime-seconds $uptime_file)
  if $uptime < $min_uptime_seconds {
    rm --force $state_file
    print --stderr $"Skipping idle check because uptime ($uptime | math floor)s is below ($min_uptime_seconds)s"
    return
  }

  let reasons = (collect-busy-reasons)
  if ($reasons | is-not-empty) {
    rm --force $state_file
    print --stderr $"Host is busy: ($reasons | str join ', ')"
    return
  }

  let since = (read-idle-since $state_file)
  if $since == null {
    mkdir ($state_file | path dirname)
    $"($now_seconds)\n" | save --force --raw $state_file
    print --stderr $"Host is idle, recorded start time ($now_seconds)"
    return
  }

  let elapsed = ($now_seconds - $since)
  if $elapsed >= $idle_seconds {
    print --stderr $"Host has been idle for ($elapsed)s, reaching ($idle_seconds)s threshold, powering off"
    ^systemctl poweroff
  } else {
    print --stderr $"Host has been idle for ($elapsed)s of ($idle_seconds)s"
  }
}
