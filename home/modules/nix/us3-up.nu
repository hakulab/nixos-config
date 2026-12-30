#!/usr/bin/env nu

# ==================================================================================================
# Start US-3 and Wait for SSH
# ==================================================================================================

def start-instance [instance: string, zone: string, project: string] {
  if (which gcloud | is-not-empty) {
    (
      ^gcloud compute instances start $instance
        $"--zone=($zone)"
        $"--project=($project)"
    )
  } else {
    (
      ^nix shell "nixpkgs#google-cloud-sdk"
        -c gcloud compute instances start $instance
          $"--zone=($zone)"
          $"--project=($project)"
    )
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
        $ssh_host true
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

# Start the us-3 GCE instance and wait until SSH accepts connections.
def main [
  --instance: string = "us-3" # Compute Engine instance name
  --zone: string = "us-west1-b" # Compute Engine zone
  --project: string = "hakula-infra" # GCP project ID
  --ssh-host: string = "GCP-US-3" # SSH host alias to poll for readiness
  --timeout-seconds: int = 180 # Maximum seconds to wait for SSH readiness
  --interval-seconds: int = 3 # Seconds between SSH readiness probes
] {
  start-instance $instance $zone $project
  wait-for-ssh $ssh_host $timeout_seconds $interval_seconds
}
