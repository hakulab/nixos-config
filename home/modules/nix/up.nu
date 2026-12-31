#!/usr/bin/env nu

# ==================================================================================================
# Start a GCP Host and Wait for SSH
# ==================================================================================================

def resolve-host [hosts_file: path, host: string]: nothing -> record {
  let hosts = ($hosts_file | open)
  let target = ($hosts | get --optional $host)

  if $target == null {
    let available = ($hosts | columns | sort | str join ", ")
    error make {msg: $"Unknown host '($host)'. Available hosts: ($available)"}
  }

  $target
}

def start-instance [instance: string, zone: string, project: string] {
  let args = [
    compute
    instances
    start
    $instance
    $"--zone=($zone)"
    $"--project=($project)"
  ]

  if (which gcloud | is-not-empty) {
    ^gcloud ...$args
  } else {
    ^nix shell "nixpkgs#google-cloud-sdk" -c gcloud ...$args
  }
}

def wait-for-ssh [ssh_host: string, timeout_seconds: int, interval_seconds: int] {
  let deadline = ((date now) + ($timeout_seconds | into duration --unit sec))
  let sleep_step = ($interval_seconds | into duration --unit sec)

  loop {
    let probe = (
      ^ssh
        -o ConnectTimeout=5
        -o BatchMode=yes
        $ssh_host "true"
      | complete
    )
    if $probe.exit_code == 0 {
      print --stderr $"($ssh_host) is ready"
      return
    }

    if (date now) >= $deadline {
      error make {msg: $"Timed out waiting for ($ssh_host) after ($timeout_seconds)s"}
    }

    sleep $sleep_step
  }
}

# Start a GCE instance and wait until SSH accepts connections.
def main [
  host: string # Host name from data/servers.nix (e.g. us-3)
  --hosts-file: path # JSON map of host name to instance, zone, project, and ssh_host
  --timeout-seconds: int = 180 # Maximum seconds to wait for SSH readiness
  --interval-seconds: int = 3 # Seconds between SSH readiness checks
] {
  if $hosts_file == null {
    error make {msg: "Missing required --hosts-file path"}
  }

  let target = (resolve-host $hosts_file $host)
  start-instance $target.instance $target.zone $target.project
  wait-for-ssh $target.ssh_host $timeout_seconds $interval_seconds
}
