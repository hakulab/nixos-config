#!/usr/bin/env nu

# ==================================================================================================
# Mail Backup Preparation Tests
# ==================================================================================================

use std/assert
use std-rfc/str
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "prepare-mail.nu")

def setup-fixture [--missing-pass]: nothing -> record {
  let dir = (mktemp -d)
  let state_dir = ($dir | path join "state")
  let log = ($dir | path join "calls.jsonl")
  let captured = ($dir | path join "captured.mbsyncrc")
  mkdir $state_dir
  touch $log

  let qq_pass = ($dir | path join "qq-pass")
  let hakula_pass = ($dir | path join "hakula-pass")
  let gmail_pass = ($dir | path join "gmail-pass")

  if not $missing_pass {
    "dummy-qq-pass\n" | save $qq_pass
  }
  "dummy-hakula-pass\n" | save $hakula_pass
  "dummy-gmail-pass\n" | save $gmail_pass

  let config = ($dir | path join "config.json")
  {
    accounts: {
      qq: {
        host: "imap.qq.com"
        port: 993
        user: "1517242376@qq.com"
        passwordFile: $qq_pass
        patterns: ["*"]
      }
      hakula: {
        host: "imap.exmail.qq.com"
        port: 993
        user: "i@hakula.xyz"
        passwordFile: $hakula_pass
        patterns: ["*"]
      }
      gmail: {
        host: "imap.gmail.com"
        port: 993
        user: "hakula139@gmail.com"
        passwordFile: $gmail_pass
        patterns: ["[Gmail]/All Mail"]
      }
    }
  }
  | to json
  | save $config

  {
    dir: $dir
    state_dir: $state_dir
    config: $config
    log: $log
    captured: $captured
    qq_pass: $qq_pass
    hakula_pass: $hakula_pass
    gmail_pass: $gmail_pass
  }
}

def invoke [
  fixture: record
  --extra-env: record = {}
]: nothing -> record {
  let run = with-env (
    {
      PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
      STUB_LOG: $fixture.log
      STUB_CAPTURE_CONFIG: $fixture.captured
    }
    | merge $extra_env
  ) {
    run-script $SCRIPT --config $fixture.config $fixture.state_dir
  }

  let calls = if ((open --raw $fixture.log | str trim) | is-empty) {
    []
  } else {
    open --raw $fixture.log | from json --objects | get args
  }

  {
    run: $run
    calls: $calls
  }
}

def "test prepare-mail generates read-only mbsyncrc and cleans up temp config" [] {
  let fx = (setup-fixture)
  let existing_file = ($fx.state_dir | path join "maildir/qq/existing-state")
  mkdir ($existing_file | path dirname)
  "keep-me" | save $existing_file

  let result = (invoke $fx)

  assert equal $result.run.exit_code 0 $result.run.stderr
  assert equal ($result.calls | length) 1
  assert equal $result.calls.0.0 "-c"
  assert equal $result.calls.0.2 "--all"

  # Temporary mbsyncrc directory must be cleaned up after mbsync finishes.
  let mbsyncrc_path = $result.calls.0.1
  assert not ($mbsyncrc_path | path exists)
  assert not (($mbsyncrc_path | path dirname) | path exists)

  # Existing Maildir contents must remain intact for incremental pulls.
  assert equal (open --raw $existing_file) "keep-me"
  assert equal (($fx.state_dir | path join "maildir/hakula") | path type) "dir"
  assert equal (($fx.state_dir | path join "maildir/gmail") | path type) "dir"

  let maildir = ($fx.state_dir | path join "maildir")
  let expected_rc = (
    $"
    IMAPAccount gmail
    Host imap.gmail.com
    Port 993
    User hakula139@gmail.com
    PassCmd \"cat ($fx.gmail_pass)\"
    TLSType IMAPS

    IMAPStore gmail-remote
    Account gmail

    MaildirStore gmail-local
    SubFolders Verbatim
    Path ($maildir)/gmail/
    Inbox ($maildir)/gmail/INBOX

    Channel gmail
    Far :gmail-remote:
    Near :gmail-local:
    Patterns \"[Gmail]/All Mail\"
    Create Near
    Expunge None
    Remove None
    Sync Pull
    SyncState *

    IMAPAccount hakula
    Host imap.exmail.qq.com
    Port 993
    User i@hakula.xyz
    PassCmd \"cat ($fx.hakula_pass)\"
    TLSType IMAPS

    IMAPStore hakula-remote
    Account hakula

    MaildirStore hakula-local
    SubFolders Verbatim
    Path ($maildir)/hakula/
    Inbox ($maildir)/hakula/INBOX

    Channel hakula
    Far :hakula-remote:
    Near :hakula-local:
    Patterns *
    Create Near
    Expunge None
    Remove None
    Sync Pull
    SyncState *

    IMAPAccount qq
    Host imap.qq.com
    Port 993
    User 1517242376@qq.com
    PassCmd \"cat ($fx.qq_pass)\"
    TLSType IMAPS

    IMAPStore qq-remote
    Account qq

    MaildirStore qq-local
    SubFolders Verbatim
    Path ($maildir)/qq/
    Inbox ($maildir)/qq/INBOX

    Channel qq
    Far :qq-remote:
    Near :qq-local:
    Patterns *
    Create Near
    Expunge None
    Remove None
    Sync Pull
    SyncState *
    "
    | str dedent
  ) + "\n"

  assert equal (open --raw $fx.captured) $expected_rc
}

def "test prepare-mail cleans up temp config when mbsync fails" [] {
  let fx = (setup-fixture)
  let result = (invoke $fx --extra-env {STUB_FAIL_MBSYNC: "1"})

  assert equal $result.run.exit_code 1
  assert str contains $result.run.stderr "simulated mbsync failure"

  let mbsyncrc_path = $result.calls.0.1
  assert not ($mbsyncrc_path | path exists)
  assert not (($mbsyncrc_path | path dirname) | path exists)
}

def "test prepare-mail fails before invoking mbsync when password file is missing" [] {
  let fx = (setup-fixture --missing-pass)
  let result = (invoke $fx)

  assert ($result.run.exit_code != 0)
  assert str contains $result.run.stderr "Missing password file for mail account qq:"
  assert equal $result.calls []
}
