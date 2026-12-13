#!/usr/bin/env nu

# ==================================================================================================
# Vaultwarden Backup Verifier
# ==================================================================================================
# Validates a restored Vaultwarden backup directory without leaking database rows, attachment IDs,
# or key material to stdout or stderr.
# ==================================================================================================

# Verify the SQLite database, attachment files, and RSA private key in a restored backup directory.
def main [
  dir: path # Restored Vaultwarden backup directory
] {
  let db = ($dir | path join "db.sqlite3")
  if ($db | path type) != "file" {
    error make {msg: "SQLite database not found: db.sqlite3"}
  }

  let integrity = (^sqlite3 -readonly $db "PRAGMA integrity_check;" | complete)
  if $integrity.exit_code != 0 or ($integrity.stdout | str trim) != "ok" {
    error make {msg: "SQLite integrity_check failed"}
  }
  print "SQLite integrity_check: ok"

  let attachments = (
    ^sqlite3
      -readonly
      -separator "\t"
      $db
      "SELECT cipher_uuid, id FROM attachments;"
    | complete
  )
  if $attachments.exit_code != 0 {
    error make {msg: "Failed to query attachments table"}
  }

  let rows = (
    $attachments.stdout
    | lines
    | where {|line| not ($line | is-empty) }
  )
  let total = ($rows | length)
  mut missing = 0

  for row in $rows {
    let parts = ($row | split row "\t")
    if ($parts | length) != 2 {
      error make {msg: "Unexpected row shape from attachments table"}
    }

    if ($dir | path join "attachments" $parts.0 $parts.1 | path type) != "file" {
      $missing += 1
    }
  }

  if $missing > 0 {
    error make {msg: $"Missing ($missing) of ($total) attachment file\(s\)"}
  }
  print $"Attachments verified: ($total)"

  let key = ($dir | path join "rsa_key.pem")
  if ($key | path type) != "file" {
    error make {msg: "RSA private key not found: rsa_key.pem"}
  }

  let key_check = (
    ^openssl pkey
      -in $key
      -check
      -noout
    | complete
  )
  if $key_check.exit_code != 0 {
    error make {msg: "RSA key verification failed"}
  }
  print "RSA key verified"
}
