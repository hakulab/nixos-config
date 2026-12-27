#!/usr/bin/env nu

# ==================================================================================================
# Mail Backup Preparation
# ==================================================================================================
# Generates a runtime mbsyncrc configured for strictly read-only IMAP pulls and syncs all accounts
# into a persistent Maildir under the target state directory.
# ==================================================================================================

use std-rfc/str

# Check that an account's password file exists and is non-empty without revealing its contents.
def check-password-file [name: string, file: string]: nothing -> nothing {
  if not ($file | path exists) {
    error make {msg: $"Missing password file for mail account ($name): ($file)"}
  }

  let non_empty = try {
    open --raw $file | into string | str trim | is-not-empty
  } catch {
    false
  }

  if not $non_empty {
    error make {msg: $"Empty or unreadable password file for mail account ($name): ($file)"}
  }
}

# Format an mbsync Patterns token, quoting values that contain whitespace or quotes.
def format-pattern [pattern: string]: nothing -> string {
  if ($pattern =~ '[\s"\\]') {
    let escaped = ($pattern | str replace --all '\' '\\' | str replace --all '"' '\"')
    $"\"($escaped)\""
  } else {
    $pattern
  }
}

# Render one account's mbsyncrc stanza for read-only IMAPS pull into Maildir.
def render-account [name: string, account: record, maildir_path: path]: nothing -> string {
  let inbox_path = ($maildir_path | path join "INBOX")
  let patterns = (
    $account.patterns?
    | default ["*"]
    | each {|p| format-pattern $p }
    | str join " "
  )

  (
    $"
    IMAPAccount ($name)
    Host ($account.host)
    Port 993
    User ($account.user)
    PassCmd \"cat ($account.passwordFile)\"
    TLSType IMAPS
    PipelineDepth 50

    IMAPStore ($name)-remote
    Account ($name)

    MaildirStore ($name)-local
    SubFolders Verbatim
    Path ($maildir_path)/
    Inbox ($inbox_path)

    Channel ($name)
    Far :($name)-remote:
    Near :($name)-local:
    Patterns ($patterns)
    Create Near
    Expunge Near
    Remove Near
    Sync Pull
    SyncState *
    "
    | str dedent
  )
}

# Pull all configured IMAP accounts into <state_dir>/maildir via mbsync.
def main [
  --config: path # Wrapper-supplied JSON describing the IMAP accounts
  state_dir: path # Persistent target state directory holding the Maildir tree
]: nothing -> nothing {
  let cfg = (open $config)
  let account_names = ($cfg.accounts | columns | sort)
  if ($account_names | is-empty) {
    error make {msg: "No mail accounts configured"}
  }

  let maildir_root = ($state_dir | path join "maildir")
  mkdir $maildir_root

  let stanzas = (
    $account_names
    | each {|name|
      let account = ($cfg.accounts | get $name)
      check-password-file $name $account.passwordFile

      let account_dir = ($maildir_root | path join $name)
      mkdir $account_dir
      render-account $name $account $account_dir
    }
  )

  let tmp_dir = (mktemp -d)
  try {
    ^chmod 700 $tmp_dir

    let mbsyncrc = ($tmp_dir | path join "mbsyncrc")
    ^install -m 0600 "/dev/null" $mbsyncrc
    $"($stanzas | str join "\n\n")\n" | save --force $mbsyncrc

    for name in $account_names {
      print $"==> Syncing IMAP account ($name) with mbsync..."
      ^mbsync -c $mbsyncrc $name
    }
    print "==> Mail backup preparation complete"
  } catch {|err|
    rm -rf $tmp_dir
    error make $err
  }

  rm -rf $tmp_dir
}
