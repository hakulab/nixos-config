#!/usr/bin/env nu

# ==================================================================================================
# Start US-3 Helper Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "us3-up.nu")

def write-stub [dir: path, name: string, body: string] {
  let target = ($dir | path join $name)
  $"#!($nu.current-exe)\n($body)\n" | save --force --raw $target
  ^chmod 755 $target
}

def make-env [
  --with-gcloud
  --ssh-failures: int = 0
]: nothing -> record {
  let root = (mktemp -d | path expand --strict)
  let bin = ($root | path join "bin")
  let log = ($root | path join "calls.log")
  let ssh_count_file = ($root | path join "ssh-count")

  mkdir $bin
  "" | save --raw $log
  "0" | save --raw $ssh_count_file

  if $with_gcloud {
    write-stub $bin "gcloud" (
      "def --wrapped main [...args: string] {\n"
      + $"  {command: 'gcloud', args: $args} | to json --raw | $\"\($in\)\\n\" | save --append ($log | to json)\n"
      + "}"
    )
  }

  write-stub $bin "nix" (
    "def --wrapped main [...args: string] {\n"
    + $"  {command: 'nix', args: $args} | to json --raw | $\"\($in\)\\n\" | save --append ($log | to json)\n"
    + "}"
  )

  write-stub $bin "ssh" (
    "def --wrapped main [...args] {\n"
    + $"  let count_file = ($ssh_count_file | to json)\n"
    + "  let attempt = ((open --raw $count_file | str trim | into int) + 1)\n"
    + "  $attempt | into string | save --force --raw $count_file\n"
    + "  let argv = ($args | each { into string })\n"
    + $"  {command: 'ssh', args: $argv} | to json --raw | $\"\($in\)\\n\" | save --append ($log | to json)\n"
    + $"  if $attempt <= ($ssh_failures) { exit 255 }\n"
    + "}"
  )

  {
    bin: $bin
    log: $log
  }
}

def run-us3-up [
  ctx: record
  argv: list<string> = []
]: nothing -> record {
  let run = (
    with-env {PATH: [$ctx.bin]} {
      run-script $SCRIPT ...$argv
    }
  )

  {
    run: $run
    calls: (open --raw $ctx.log | from json --objects)
  }
}

def "test uses gcloud directly when on PATH" [] {
  let ctx = (make-env --with-gcloud --ssh-failures 0)
  let res = (run-us3-up $ctx [--timeout-seconds 5 --interval-seconds 0])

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
  let res = (run-us3-up $ctx [--timeout-seconds 5 --interval-seconds 0])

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
  let res = (run-us3-up $ctx [--timeout-seconds 5 --interval-seconds 0])

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert ($res.run.stderr | str contains "GCP-US-3 is ready")
  assert equal ($res.calls | where command == "ssh" | length) 3
}

def "test fails on ssh readiness timeout" [] {
  let ctx = (make-env --with-gcloud --ssh-failures 10)
  let res = (run-us3-up $ctx [--timeout-seconds 0 --interval-seconds 0])

  assert ($res.run.exit_code != 0)
  assert ($res.run.stderr | str contains "Timed out waiting for GCP-US-3 after 0s")
}
