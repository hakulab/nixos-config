#!/usr/bin/env nu

# ==================================================================================================
# Mail Backup Preparation Tests
# ==================================================================================================

use std/assert
use std-rfc/str
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "prepare-mail.nu")

def setup-fixture [
  --whitespace-pass
]: nothing -> record {
  let dir = (mktemp -d)
  let state_dir = ($dir | path join "state")
  let log = ($dir | path join "calls.jsonl")
  let captured = ($dir | path join "captured.mbsyncrc")
  mkdir $state_dir
  touch $log

  let alpha_pass = ($dir | path join "alpha-pass")
  let archive_pass = ($dir | path join "archive-pass")

  (if $whitespace_pass { "   \n\t\n" } else { "dummy-alpha-pass\n" }) | save $alpha_pass
  "dummy-archive-pass\n" | save $archive_pass

  let config = ($dir | path join "config.json")
  {
    accounts: {
      alpha: {
        host: "imap.alpha.example"
        port: 993
        user: "alpha@alpha.example"
        passwordFile: $alpha_pass
        patterns: ["*"]
      }
      archive: {
        host: "imap.archive.example"
        port: 993
        user: "archive@archive.example"
        passwordFile: $archive_pass
        patterns: ["[Archive]/All Mail"]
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
    alpha_pass: $alpha_pass
    archive_pass: $archive_pass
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
  let existing_file = ($fx.state_dir | path join "maildir/alpha/existing-state")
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
  assert equal (($fx.state_dir | path join "maildir/archive") | path type) "dir"

  let maildir = ($fx.state_dir | path join "maildir")
  let expected_rc = (
    $"
    IMAPAccount alpha
    Host imap.alpha.example
    Port 993
    User alpha@alpha.example
    PassCmd \"cat ($fx.alpha_pass)\"
    TLSType IMAPS

    IMAPStore alpha-remote
    Account alpha

    MaildirStore alpha-local
    SubFolders Verbatim
    Path ($maildir)/alpha/
    Inbox ($maildir)/alpha/INBOX

    Channel alpha
    Far :alpha-remote:
    Near :alpha-local:
    Patterns *
    Create Near
    Expunge None
    Remove None
    Sync Pull
    SyncState *

    IMAPAccount archive
    Host imap.archive.example
    Port 993
    User archive@archive.example
    PassCmd \"cat ($fx.archive_pass)\"
    TLSType IMAPS

    IMAPStore archive-remote
    Account archive

    MaildirStore archive-local
    SubFolders Verbatim
    Path ($maildir)/archive/
    Inbox ($maildir)/archive/INBOX

    Channel archive
    Far :archive-remote:
    Near :archive-local:
    Patterns \"[Archive]/All Mail\"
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

def "test prepare-mail fails before invoking mbsync when password file is empty" [] {
  let fx = (setup-fixture --whitespace-pass)
  let result = (invoke $fx)

  assert ($result.run.exit_code != 0)
  assert str contains $result.run.stderr "Empty or unreadable password file for mail account alpha:"
  assert equal $result.calls []
}
