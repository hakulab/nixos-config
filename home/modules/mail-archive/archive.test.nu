#!/usr/bin/env nu

# ==================================================================================================
# IMAP Mail Archive Runner Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "archive.nu")
const REF_DATE = "2026-05-09T00:00:00Z"

def setup-fixture [
  --missing-hakula-pass
  --empty-qq-pass
  --delete-source = true
  --max-messages-per-second: any = 5
]: nothing -> record {
  let dir = (mktemp -d)
  let log = ($dir | path join "calls.jsonl")
  touch $log

  let hakula_pass = ($dir | path join "hakula-pass")
  let qq_pass = ($dir | path join "qq-pass")

  if not $missing_hakula_pass {
    "dummy-hakula-password\n" | save $hakula_pass
  }
  if $empty_qq_pass {
    touch $qq_pass
  } else {
    "dummy-qq-password\n" | save $qq_pass
  }

  let config = ($dir | path join "config.json")
  {
    jobs: {
      hakula: {
        source: {
          host: "imap.exmail.qq.com"
          port: 993
          user: "i@hakula.xyz"
          passwordFile: $hakula_pass
        }
        target: {
          host: "imap.qq.com"
          port: 993
          user: "1517242376@qq.com"
          passwordFile: $qq_pass
        }
        minAgeDays: 365
        deleteSource: true
        maxMessagesPerSecond: 5
        folders: [
          {
            from: "INBOX"
            to: "Archive/Hakula/Inbox"
            recursive: false
          }
          {
            from: "Sent Messages"
            to: "Archive/Hakula/Sent"
            recursive: false
          }
          {
            from: "Work.2025 (Q1)+[a|b]@x"
            to: "Archive/Hakula/Work|Q1$1"
            recursive: false
          }
          {
            from: "Others"
            to: "Archive/Hakula/Others"
            recursive: true
          }
        ]
        extraArgs: ["--useuid"]
      }
      qq: {
        source: {
          host: "imap.qq.com"
          port: 993
          user: "1517242376@qq.com"
          passwordFile: $qq_pass
        }
        target: {
          host: "imap.qq.com"
          port: 993
          user: "1517242376@qq.com"
          passwordFile: $qq_pass
        }
        minAgeDays: 365
        deleteSource: $delete_source
        maxMessagesPerSecond: $max_messages_per_second
        folders: [
          {
            from: "INBOX"
            to: "Archive/QQ/Inbox"
            recursive: false
          }
        ]
        extraArgs: []
      }
    }
  }
  | to json
  | save $config

  {
    config: $config
    log: $log
    hakula_pass: $hakula_pass
    qq_pass: $qq_pass
  }
}

def invoke [
  fixture: record
  extra_args: list<string>
  --fail-user: string = ""
]: nothing -> record {
  let run = with-env {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    TMPDIR: "/tmp"
    STUB_LOG: $fixture.log
    STUB_FAIL_USER: $fail_user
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

def "test cross-account and same-account jobs invoke imapsync with expected flags" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx [])

  assert equal $result.run {
    stdout: ""
    stderr: ""
    exit_code: 0
  }

  assert equal $result.calls [
    [
      "--host1" "imap.exmail.qq.com"
      "--port1" "993"
      "--ssl1"
      "--sslargs1" "SSL_verify_mode=1"
      "--user1" "i@hakula.xyz"
      "--passfile1" $fx.hakula_pass
      "--host2" "imap.qq.com"
      "--port2" "993"
      "--ssl2"
      "--sslargs2" "SSL_verify_mode=1"
      "--user2" "1517242376@qq.com"
      "--passfile2" $fx.qq_pass
      "--nolog"
      "--noreleasecheck"
      "--tmpdir" "/tmp"
      "--pidfile" ""
      "--search1" "BEFORE 09-May-2025"
      "--folder" "INBOX"
      "--regextrans2" 's|^INBOX$|Archive/Hakula/Inbox|'
      "--folder" "Sent Messages"
      "--regextrans2" 's|^Sent Messages$|Archive/Hakula/Sent|'
      "--folder" "Work.2025 (Q1)+[a|b]@x"
      "--regextrans2" 's|^Work\.2025 \(Q1\)\+\[a\|b\]\@x$|Archive/Hakula/Work\|Q1\$1|'
      "--folderrec" "Others"
      "--regextrans2" 's|^Others(?=/|$)|Archive/Hakula/Others|'
      "--maxmessagespersecond" "5"
      "--delete1"
      "--useuid"
    ]
    [
      "--host1" "imap.qq.com"
      "--port1" "993"
      "--ssl1"
      "--sslargs1" "SSL_verify_mode=1"
      "--user1" "1517242376@qq.com"
      "--passfile1" $fx.qq_pass
      "--host2" "imap.qq.com"
      "--port2" "993"
      "--ssl2"
      "--sslargs2" "SSL_verify_mode=1"
      "--user2" "1517242376@qq.com"
      "--passfile2" $fx.qq_pass
      "--nolog"
      "--noreleasecheck"
      "--tmpdir" "/tmp"
      "--pidfile" ""
      "--search1" "BEFORE 09-May-2025"
      "--folder" "INBOX"
      "--regextrans2" 's|^INBOX$|Archive/QQ/Inbox|'
      "--maxmessagespersecond" "5"
      "--delete1"
    ]
  ]
}

def "test dry-run passes --dry and omits --delete1" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx ["--job" "qq" "--dry-run"])

  assert equal $result.run.exit_code 0 $result.run.stderr
  assert equal $result.calls [
    [
      "--host1" "imap.qq.com"
      "--port1" "993"
      "--ssl1"
      "--sslargs1" "SSL_verify_mode=1"
      "--user1" "1517242376@qq.com"
      "--passfile1" $fx.qq_pass
      "--host2" "imap.qq.com"
      "--port2" "993"
      "--ssl2"
      "--sslargs2" "SSL_verify_mode=1"
      "--user2" "1517242376@qq.com"
      "--passfile2" $fx.qq_pass
      "--nolog"
      "--noreleasecheck"
      "--tmpdir" "/tmp"
      "--pidfile" ""
      "--search1" "BEFORE 09-May-2025"
      "--folder" "INBOX"
      "--regextrans2" 's|^INBOX$|Archive/QQ/Inbox|'
      "--maxmessagespersecond" "5"
      "--dry"
    ]
  ]
}

def "test list-folders passes --justfolders and --dry and omits archive filters" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx ["--job" "hakula" "--list-folders"])

  assert equal $result.run.exit_code 0 $result.run.stderr
  assert equal $result.calls [
    [
      "--host1" "imap.exmail.qq.com"
      "--port1" "993"
      "--ssl1"
      "--sslargs1" "SSL_verify_mode=1"
      "--user1" "i@hakula.xyz"
      "--passfile1" $fx.hakula_pass
      "--host2" "imap.qq.com"
      "--port2" "993"
      "--ssl2"
      "--sslargs2" "SSL_verify_mode=1"
      "--user2" "1517242376@qq.com"
      "--passfile2" $fx.qq_pass
      "--nolog"
      "--noreleasecheck"
      "--tmpdir" "/tmp"
      "--pidfile" ""
      "--justfolders"
      "--dry"
      "--useuid"
    ]
  ]
}

def "test deleteSource false and null maxMessagesPerSecond omit those flags" [] {
  let fx = (setup-fixture --delete-source=false --max-messages-per-second null)
  let result = (invoke $fx ["--job" "qq"])

  assert equal $result.run.exit_code 0 $result.run.stderr
  assert equal $result.calls [
    [
      "--host1" "imap.qq.com"
      "--port1" "993"
      "--ssl1"
      "--sslargs1" "SSL_verify_mode=1"
      "--user1" "1517242376@qq.com"
      "--passfile1" $fx.qq_pass
      "--host2" "imap.qq.com"
      "--port2" "993"
      "--ssl2"
      "--sslargs2" "SSL_verify_mode=1"
      "--user2" "1517242376@qq.com"
      "--passfile2" $fx.qq_pass
      "--nolog"
      "--noreleasecheck"
      "--tmpdir" "/tmp"
      "--pidfile" ""
      "--search1" "BEFORE 09-May-2025"
      "--folder" "INBOX"
      "--regextrans2" 's|^INBOX$|Archive/QQ/Inbox|'
    ]
  ]
}

def "test unknown job fails without invoking imapsync" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx ["--job" "nonexistent"])

  assert equal $result.run.exit_code 1
  assert str contains $result.run.stderr "unknown job `nonexistent`"
  assert equal $result.calls []
}

def "test missing password file fails job without blocking remaining jobs" [] {
  let fx = (setup-fixture --missing-hakula-pass)
  let result = (invoke $fx [])

  assert equal $result.run.exit_code 1
  assert str contains $result.run.stderr "mail-archive [hakula]: missing source password file:"
  assert str contains $result.run.stderr $fx.hakula_pass
  assert equal ($result.calls | length) 1
  assert equal ($result.calls | get 0 | where $it == "1517242376@qq.com" | length) 2
}

def "test empty password file fails cleanly and continues checking remaining jobs" [] {
  let fx = (setup-fixture --empty-qq-pass)
  let result = (invoke $fx [])

  assert equal $result.run.exit_code 1
  assert str contains $result.run.stderr "mail-archive [hakula]: empty or unreadable target password file:"
  assert str contains $result.run.stderr "mail-archive [qq]: empty or unreadable source password file:"
  assert str contains $result.run.stderr $fx.qq_pass
  assert not ($result.run.stderr | str contains "dummy-hakula-password")
  assert equal $result.calls []
}

def "test imapsync failure continues remaining jobs and exits non-zero" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx [] --fail-user "i@hakula.xyz")

  assert equal $result.run.exit_code 1
  assert str contains $result.run.stderr "mail-archive [hakula]: imapsync failed"
  assert equal ($result.calls | length) 2
}
