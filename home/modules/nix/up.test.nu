#!/usr/bin/env nu

# ==================================================================================================
# Start GCP Host Helper Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "up.nu")

def make-env [
  --with-gcloud
  --gcloud-exit: int = 0
  --nix-exit: int = 0
  --ssh-failures: int = 0
]: nothing -> record {
  let root = (mktemp -d | path expand --strict)
  let bin = ($root | path join "bin")
  let log = ($root | path join "stub.log")
  let ssh_count_file = ($root | path join "ssh-count")
  let hosts_file = ($root | path join "hosts.json")

  mkdir $bin
  "" | save --raw $log
  "0" | save --raw $ssh_count_file
  (
    {
      us-3: {
        instance: "us-3"
        zone: "us-west1-b"
        project: "hakula-infra"
        ssh_host: "GCP-US-3"
      }
      tw-1: {
        instance: "tw-1"
        zone: "asia-east1-b"
        project: "hakula-infra"
        ssh_host: "GCP-TW-1"
      }
    }
    | to json
    | save --raw $hosts_file
  )

  let stubs = if $with_gcloud {
    ["gcloud" "nix" "ssh"]
  } else {
    ["nix" "ssh"]
  }
  for name in $stubs {
    ^ln -s ($env.NU_TEST_STUBS | path join $name) ($bin | path join $name)
  }

  {
    bin: $bin
    log: $log
    hosts_file: $hosts_file
    ssh_count_file: $ssh_count_file
    gcloud_exit: ($gcloud_exit | into string)
    nix_exit: ($nix_exit | into string)
    ssh_failures: ($ssh_failures | into string)
  }
}

def run-up [
  ctx: record
  argv: list<string> = []
]: nothing -> record {
  let env_overrides = {
    PATH: [$ctx.bin]
    STUB_LOG: $ctx.log
    STUB_SSH_COUNT_FILE: $ctx.ssh_count_file
    STUB_GCLOUD_EXIT: $ctx.gcloud_exit
    STUB_NIX_EXIT: $ctx.nix_exit
    STUB_SSH_FAILURES: $ctx.ssh_failures
  }

  let run = (
    with-env $env_overrides {
      run-script $SCRIPT --hosts-file $ctx.hosts_file ...$argv
    }
  )

  {
    run: $run
    calls: (open --raw $ctx.log | from json --objects)
  }
}

def "test uses gcloud directly when on PATH" [] {
  let ctx = (make-env --with-gcloud --ssh-failures 0)
  let res = (run-up $ctx [us-3 --timeout-seconds 5 --interval-seconds 0])

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert ($res.run.stderr | str contains "GCP-US-3 is ready")
  assert equal $res.calls [
    {
      command: "gcloud"
      args: [compute instances start us-3 "--zone=us-west1-b" "--project=hakula-infra"]
    }
    {
      command: "ssh"
      args: [-o "ConnectTimeout=5" -o "BatchMode=yes" GCP-US-3 "true"]
    }
  ]
}

def "test falls back to nix shell when gcloud is absent" [] {
  let ctx = (make-env --ssh-failures 0)
  let res = (run-up $ctx [us-3 --timeout-seconds 5 --interval-seconds 0])

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.calls [
    {
      command: "nix"
      args: [
        shell
        "nixpkgs#google-cloud-sdk"
        -c
        gcloud
        compute
        instances
        start
        us-3
        "--zone=us-west1-b"
        "--project=hakula-infra"
      ]
    }
    {
      command: "ssh"
      args: [-o "ConnectTimeout=5" -o "BatchMode=yes" GCP-US-3 "true"]
    }
  ]
}

def "test retries ssh until ready" [] {
  let ctx = (make-env --with-gcloud --ssh-failures 2)
  let res = (run-up $ctx [us-3 --timeout-seconds 5 --interval-seconds 0])

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert ($res.run.stderr | str contains "GCP-US-3 is ready")
  assert equal ($res.calls | where command == "ssh" | length) 3
}

def "test fails on ssh readiness timeout" [] {
  let ctx = (make-env --with-gcloud --ssh-failures 10)
  let res = (run-up $ctx [us-3 --timeout-seconds 0 --interval-seconds 0])

  assert ($res.run.exit_code != 0)
  assert ($res.run.stderr | str contains "Timed out waiting for GCP-US-3 after 0s")
}

def "test gcloud failure aborts before polling ssh" [] {
  let ctx = (make-env --with-gcloud --gcloud-exit 1)
  let res = (run-up $ctx [us-3 --timeout-seconds 5 --interval-seconds 0])

  assert equal $res.run.exit_code 1
  assert equal ($res.calls | where command == "ssh") []
}

def "test nix shell failure aborts before polling ssh" [] {
  let ctx = (make-env --nix-exit 1)
  let res = (run-up $ctx [us-3 --timeout-seconds 5 --interval-seconds 0])

  assert equal $res.run.exit_code 1
  assert equal ($res.calls | where command == "ssh") []
}

def "test unknown host fails with available hosts list" [] {
  let ctx = (make-env --with-gcloud)
  let res = (run-up $ctx [us-9 --timeout-seconds 5 --interval-seconds 0])

  assert ($res.run.exit_code != 0)
  assert ($res.run.stderr | str contains "Unknown host 'us-9'")
  assert ($res.run.stderr | str contains "Available hosts: tw-1, us-3")
  assert equal $res.calls []
}
