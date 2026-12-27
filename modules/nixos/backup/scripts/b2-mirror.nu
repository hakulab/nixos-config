#!/usr/bin/env nu

# ==================================================================================================
# B2 to Google Drive Encrypted Mirror
# ==================================================================================================
# Configures rclone B2 and crypt remotes via environment variables from systemd credentials and
# mirrors a Backblaze B2 bucket to an encrypted Google Drive destination with dated archive backups.
# ==================================================================================================

# Read a required credential file without exposing its content in error messages.
def read-credential [credentials_dir: path, name: string]: nothing -> string {
  let file = ($credentials_dir | path join $name)
  if not ($file | path exists) {
    error make {msg: $"Missing credential file: ($name)"}
  }

  let value = (open --raw $file | into string | str trim)
  if ($value | is-empty) {
    error make {msg: $"Empty credential file: ($name)"}
  }

  $value
}

# Obscure a secret via rclone stdin so plaintext never appears in process arguments.
def obscure-secret [label: string, secret: string]: nothing -> string {
  let result = ($secret | ^rclone obscure - | complete)
  if $result.exit_code != 0 {
    error make {msg: $"rclone obscure failed for ($label) with exit ($result.exit_code)"}
  }

  let obscured = ($result.stdout | str trim)
  if ($obscured | is-empty) {
    error make {msg: $"rclone obscure returned empty output for ($label)"}
  }

  $obscured
}

# Mirror a Backblaze B2 bucket to an rclone crypt remote on Google Drive.
def main [
  --config: path # Wrapper-supplied JSON describing the B2 mirror job
  --reference-date: string # Override current UTC timestamp (ISO 8601) for archive directory date
]: nothing -> nothing {
  let credentials_dir = ($env.CREDENTIALS_DIRECTORY? | default "")
  if ($credentials_dir | is-empty) {
    error make {msg: "CREDENTIALS_DIRECTORY is not set"}
  }

  let cfg = (open $config)

  let b2_key_id = (read-credential $credentials_dir "b2-key-id")
  let b2_app_key = (read-credential $credentials_dir "b2-app-key")
  let crypt_password = (read-credential $credentials_dir "crypt-password")
  let crypt_salt = (read-credential $credentials_dir "crypt-salt")

  let obscured_password = (obscure-secret "crypt-password" $crypt_password)
  let obscured_salt = (obscure-secret "crypt-salt" $crypt_salt)

  let now = if $reference_date != null { $reference_date | into datetime } else { date now }
  let archive_date = ($now | date to-timezone utc | format date "%Y-%m-%d")
  let cutoff_date = (($now - 180day) | date to-timezone utc | format date "%Y-%m-%d")

  with-env {
    RCLONE_CONFIG_B2_TYPE: "b2"
    RCLONE_CONFIG_B2_ACCOUNT: $b2_key_id
    RCLONE_CONFIG_B2_KEY: $b2_app_key
    RCLONE_CONFIG_CRYPT_TYPE: "crypt"
    RCLONE_CONFIG_CRYPT_REMOTE: $"gdrive:($cfg.destPath)"
    RCLONE_CONFIG_CRYPT_FILENAME_ENCRYPTION: "standard"
    RCLONE_CONFIG_CRYPT_DIRECTORY_NAME_ENCRYPTION: "true"
    RCLONE_CONFIG_CRYPT_PASSWORD: $obscured_password
    RCLONE_CONFIG_CRYPT_PASSWORD2: $obscured_salt
  } {
    (
      ^rclone sync $"b2:($cfg.bucket)" "crypt:current"
        --backup-dir $"crypt:archive/($archive_date)"
        --fast-list
        --transfers "2"
        --checkers "4"
        --buffer-size "16M"
        --max-transfer "700G"
        --cutoff-mode "soft"
        --stats "1m"
        --stats-one-line
    )

    let listing = (^rclone lsf --dirs-only "crypt:archive" | complete)
    if $listing.exit_code == 0 {
      let expired = (
        $listing.stdout
        | lines
        | each {|line| $line | str trim --right --char "/" }
        | where {|dir| ($dir =~ '^\d{4}-\d{2}-\d{2}$') and ($dir < $cutoff_date) }
        | sort
      )

      for dir in $expired {
        ^rclone purge $"crypt:archive/($dir)"
      }
    }
  }
}
