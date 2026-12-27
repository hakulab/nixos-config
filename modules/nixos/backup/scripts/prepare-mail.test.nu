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
  --missing-pass
  --whitespace-pass
]: nothing -> record {
  let dir = (mktemp -d)
  let state_dir = ($dir | path join "state")
  let log = ($dir | path join "calls.jsonl")
  let captured = ($dir | path join "captured.mbsyncrc")
  mkdir $state_dir
  touch $log

  let alpha_pass = ($dir | path join "alpha-pass")
  let beta_pass = ($dir | path join "beta-pass")
  let gamma_pass = ($dir | path join "gamma-pass")

  if $whitespace_pass {
    "   \n\t\n" | save $alpha_pass
  } else if not $missing_pass {
    "dummy-alpha-pass\n" | save $alpha_pass
  }
  "dummy-beta-pass\n" | save $beta_pass
  "dummy-gamma-pass\n" | save $gamma_pass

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
      beta: {
        host: "imap.beta.example"
        port: 993
        user: "beta@beta.example"
        passwordFile: $beta_pass
        patterns: ["*"]
      }
      gamma: {
        host: "imap.gamma.example"
        port: 993
        user: "archive@gamma.example"
        passwordFile: $gamma_pass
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
    beta_pass: $beta_pass
    gamma_pass: $gamma_pass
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
  assert equal (($fx.state_dir | path join "maildir/beta") | path type) "dir"
  assert equal (($fx.state_dir | path join "maildir/gamma") | path type) "dir"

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

    IMAPAccount beta
    Host imap.beta.example
    Port 993
    User beta@beta.example
    PassCmd \"cat ($fx.beta_pass)\"
    TLSType IMAPS

    IMAPStore beta-remote
    Account beta

    MaildirStore beta-local
    SubFolders Verbatim
    Path ($maildir)/beta/
    Inbox ($maildir)/beta/INBOX

    Channel beta
    Far :beta-remote:
    Near :beta-local:
    Patterns *
    Create Near
    Expunge None
    Remove None
    Sync Pull
    SyncState *

    IMAPAccount gamma
    Host imap.gamma.example
    Port 993
    User archive@gamma.example
    PassCmd \"cat ($fx.gamma_pass)\"
    TLSType IMAPS

    IMAPStore gamma-remote
    Account gamma

    MaildirStore gamma-local
    SubFolders Verbatim
    Path ($maildir)/gamma/
    Inbox ($maildir)/gamma/INBOX

    Channel gamma
    Far :gamma-remote:
    Near :gamma-local:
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

def "test prepare-mail fails before invoking mbsync when password file is missing" [] {
  let fx = (setup-fixture --missing-pass)
  let result = (invoke $fx)

  assert ($result.run.exit_code != 0)
  assert str contains $result.run.stderr "Missing password file for mail account alpha:"
  assert equal $result.calls []
}

def "test prepare-mail fails before invoking mbsync when password file is whitespace-only" [] {
  let fx = (setup-fixture --whitespace-pass)
  let result = (invoke $fx)

  assert ($result.run.exit_code != 0)
  assert str contains $result.run.stderr "Empty or unreadable password file for mail account alpha:"
  assert equal $result.calls []
}
