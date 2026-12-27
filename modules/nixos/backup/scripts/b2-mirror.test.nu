#!/usr/bin/env nu

# ==================================================================================================
# B2 to Google Drive Mirror Tests
# ==================================================================================================

use std/assert
use std-rfc/str
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "b2-mirror.nu")
const REF_DATE = "2026-05-09T04:30:00Z"

def setup-fixture [
  --prefix: string = ""
  --omit-cred: string = ""
  --empty-cred: string = ""
]: nothing -> record {
  let dir = (mktemp -d)
  let credentials_dir = ($dir | path join "credentials")
  let runtime_dir = ($dir | path join "runtime")
  let log = ($dir | path join "calls.jsonl")
  mkdir $credentials_dir $runtime_dir
  touch $log

  let credentials = {
    "rclone.conf": (
      "
      [gdrive]
      type = drive
      scope = drive.file
      client_id = test-client-id
      client_secret = test-client-secret
      token = {\"access_token\":\"test\"}
      "
      | str dedent
    )
    "b2-key-id": "test-b2-key-id\n"
    "b2-app-key": "test-b2-app-key\n"
    "crypt-password": "super-secret-pass\n"
    "crypt-salt": "super-secret-salt\n"
  }

  for entry in ($credentials | transpose name content) {
    if $entry.name == $omit_cred {
      continue
    }
    let body = if $entry.name == $empty_cred { "   \n\t\n" } else { $entry.content }
    $body | save ($credentials_dir | path join $entry.name)
  }

  let config = ($dir | path join "config.json")
  {
    bucket: "hakula"
    sourcePrefix: $prefix
    destPath: "hakula-backup/b2/hakula"
    gdriveRemote: "gdrive"
    transfers: 2
    checkers: 4
    bufferSize: "16M"
    maxTransfer: "700G"
  }
  | to json
  | save $config

  {
    dir: $dir
    credentials_dir: $credentials_dir
    runtime_dir: $runtime_dir
    config: $config
    log: $log
  }
}

def invoke [
  fixture: record
  --extra-env: record = {}
]: nothing -> record {
  let run = with-env (
    {
      PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
      CREDENTIALS_DIRECTORY: $fixture.credentials_dir
      RUNTIME_DIRECTORY: $fixture.runtime_dir
      STUB_LOG: $fixture.log
    }
    | merge $extra_env
  ) {
    run-script $SCRIPT --config $fixture.config --reference-date $REF_DATE
  }

  let calls = if ((open --raw $fixture.log | str trim) | is-empty) {
    []
  } else {
    open --raw $fixture.log | from json --objects
  }

  {
    run: $run
    calls: $calls
  }
}

def "test mirror builds rclone config with obscured secrets and syncs whole bucket" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx)

  assert equal $result.run {
    stdout: ""
    stderr: ""
    exit_code: 0
  }

  let rclone_conf = ($fx.runtime_dir | path join "rclone.conf")
  assert equal $result.calls [
    {
      subcommand: "obscure"
      args: ["obscure" "-"]
    }
    {
      subcommand: "obscure"
      args: ["obscure" "-"]
    }
    {
      subcommand: "sync"
      args: [
        "sync"
        "b2-source:hakula"
        "crypt-dest:current"
        "--config" $rclone_conf
        "--backup-dir" "crypt-dest:archive/2026-05-09"
        "--fast-list"
        "--transfers" "2"
        "--checkers" "4"
        "--buffer-size" "16M"
        "--max-transfer" "700G"
        "--cutoff-mode" "soft"
        "--stats" "1m"
        "--stats-one-line"
      ]
    }
  ]

  let expected_conf = (
    "
    [gdrive]
    type = drive
    scope = drive.file
    client_id = test-client-id
    client_secret = test-client-secret
    token = {\"access_token\":\"test\"}

    [b2-source]
    type = b2
    account = test-b2-key-id
    key = test-b2-app-key

    [crypt-dest]
    type = crypt
    remote = gdrive:hakula-backup/b2/hakula
    filename_encryption = standard
    directory_name_encryption = true
    password = obscured:super-secret-pass
    password2 = obscured:super-secret-salt
    "
    | str dedent
  ) + "\n"

  assert equal (open --raw $rclone_conf) $expected_conf
  assert equal (ls -l $rclone_conf | get 0.mode) "rw-------"
}

def "test mirror appends trimmed sourcePrefix to B2 source" [] {
  let fx = (setup-fixture --prefix "/photos/2026/")
  let result = (invoke $fx)

  assert equal $result.run.exit_code 0 $result.run.stderr
  assert equal ($result.calls | last | get args.1) "b2-source:hakula/photos/2026"
}

def "test mirror fails cleanly when a required credential is missing" [] {
  let fx = (setup-fixture --omit-cred "crypt-salt")
  let result = (invoke $fx)

  assert ($result.run.exit_code != 0)
  assert str contains $result.run.stderr "Missing credential file: crypt-salt"
  assert equal $result.calls []
}

def "test mirror fails cleanly when a required credential is empty" [] {
  let fx = (setup-fixture --empty-cred "b2-app-key")
  let result = (invoke $fx)

  assert ($result.run.exit_code != 0)
  assert str contains $result.run.stderr "Empty credential file: b2-app-key"
  assert equal $result.calls []
}

def "test mirror propagates rclone sync failure" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx --extra-env {STUB_FAIL_SYNC: "1"})

  assert equal $result.run.exit_code 1
  assert str contains $result.run.stderr "simulated rclone sync failure"
}
