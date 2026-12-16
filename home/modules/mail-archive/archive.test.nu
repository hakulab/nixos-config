#!/usr/bin/env nu

# ==================================================================================================
# IMAP Mail Archive Runner Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "archive.nu")
const REF_DATE = "2026-05-09T00:00:00Z"

def setup-fixture [--missing-source-pass]: nothing -> record {
  let dir = (mktemp -d)
  let log = ($dir | path join "calls.jsonl")
  touch $log

  let src_pass = ($dir | path join "source-pass")
  let dst_pass = ($dir | path join "target-pass")

  if not $missing_source_pass {
    "dummy-source-password\n" | save $src_pass
  }
  "dummy-target-password\n" | save $dst_pass

  let config = ($dir | path join "config.json")
  {
    target: {
      host: "imap.target.example"
      user: "archive@example.net"
      passwordFile: $dst_pass
    }
    jobs: {
      primary: {
        source: {
          host: "imap.source.example"
          user: "alice@example.com"
          passwordFile: $src_pass
        }
        folders: {
          "INBOX": "Archive - Primary - Inbox"
          "Work.2025 (Q1)+[a|b]@x": "Archive - Work|Q1$1"
        }
      }
      self: {
        source: {
          host: "imap.target.example"
          user: "archive@example.net"
          passwordFile: $dst_pass
        }
        folders: {
          INBOX: "Archive - Self - Inbox"
        }
      }
    }
  }
  | to json
  | save $config

  {
    config: $config
    log: $log
    src_pass: $src_pass
    dst_pass: $dst_pass
  }
}

def invoke [fixture: record, extra_args: list<string>]: nothing -> record {
  let run = with-env {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    TMPDIR: "/tmp"
    STUB_LOG: $fixture.log
  } {
    run-script $SCRIPT --config $fixture.config --reference-date $REF_DATE ...$extra_args
  }

  let calls = (
    open --raw $fixture.log
    | from json --objects
    | get args
  )

  {
    run: $run
    calls: $calls
  }
}

def "test archive invokes imapsync with expected flags and escaped mappings" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx [])

  assert equal $result.run {
    stdout: ""
    stderr: ""
    exit_code: 0
  }

  assert equal $result.calls [
    [
      "--host1" "imap.source.example"
      "--port1" "993"
      "--ssl1"
      "--sslargs1" "SSL_verify_mode=1"
      "--user1" "alice@example.com"
      "--passfile1" $fx.src_pass
      "--host2" "imap.target.example"
      "--port2" "993"
      "--ssl2"
      "--sslargs2" "SSL_verify_mode=1"
      "--user2" "archive@example.net"
      "--passfile2" $fx.dst_pass
      "--nolog"
      "--noreleasecheck"
      "--tmpdir" "/tmp"
      "--pidfile" ""
      "--search1" "BEFORE 09-May-2025"
      "--folder" "INBOX"
      "--regextrans2" 's|^INBOX$|Archive - Primary - Inbox|'
      "--folder" "Work.2025 (Q1)+[a|b]@x"
      "--regextrans2" 's|^Work\.2025 \(Q1\)\+\[a\|b\]\@x$|Archive - Work\|Q1\$1|'
      "--maxmessagespersecond" "5"
      "--delete1"
    ]
    [
      "--host1" "imap.target.example"
      "--port1" "993"
      "--ssl1"
      "--sslargs1" "SSL_verify_mode=1"
      "--user1" "archive@example.net"
      "--passfile1" $fx.dst_pass
      "--host2" "imap.target.example"
      "--port2" "993"
      "--ssl2"
      "--sslargs2" "SSL_verify_mode=1"
      "--user2" "archive@example.net"
      "--passfile2" $fx.dst_pass
      "--nolog"
      "--noreleasecheck"
      "--tmpdir" "/tmp"
      "--pidfile" ""
      "--search1" "BEFORE 09-May-2025"
      "--folder" "INBOX"
      "--regextrans2" 's|^INBOX$|Archive - Self - Inbox|'
      "--maxmessagespersecond" "5"
      "--delete1"
    ]
  ]
}

def "test dry-run and list-folders omit --delete1" [] {
  let fx = (setup-fixture)

  let dry = (invoke $fx ["--job" "self" "--dry-run"])
  assert equal $dry.run.exit_code 0 $dry.run.stderr
  assert equal ($dry.calls | length) 1
  assert ("--dry" in $dry.calls.0)
  assert ("--search1" in $dry.calls.0)
  assert not ("--delete1" in $dry.calls.0)

  let fx2 = (setup-fixture)
  let listed = (invoke $fx2 ["--job" "primary" "--list-folders"])
  assert equal $listed.run.exit_code 0 $listed.run.stderr
  assert equal ($listed.calls | length) 1
  assert ("--justfolders" in $listed.calls.0)
  assert ("--dry" in $listed.calls.0)
  assert not ("--search1" in $listed.calls.0)
  assert not ("--delete1" in $listed.calls.0)
}

def "test missing password skips failing job and continues remaining jobs" [] {
  let fx = (setup-fixture --missing-source-pass)
  let result = (invoke $fx [])

  assert equal $result.run.exit_code 1
  assert str contains $result.run.stderr "mail-archive [primary]: missing source password file:"
  assert equal ($result.calls | length) 1
  assert ("archive@example.net" in $result.calls.0)
}
