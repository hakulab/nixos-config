#!/usr/bin/env nu

# ==================================================================================================
# IMAP Mail Archive Runner
# ==================================================================================================
# Archives IMAP messages older than 365 days by running imapsync for each configured job. Continues
# across jobs if one fails and exits non-zero at the end when any job fails.
# ==================================================================================================

const MIN_AGE_DAYS = 365
const MAX_MESSAGES_PER_SECOND = "5"
const MONTHS = [
  "Jan"
  "Feb"
  "Mar"
  "Apr"
  "May"
  "Jun"
  "Jul"
  "Aug"
  "Sep"
  "Oct"
  "Nov"
  "Dec"
]

# Formats an RFC 3501 IMAP BEFORE search clause for messages older than `MIN_AGE_DAYS`.
def format-before-search [reference: datetime]: nothing -> string {
  let cutoff = ($reference - ($MIN_AGE_DAYS * 1day) | date to-timezone utc | into record)
  let day = ($cutoff.day | into string | fill -a right -c "0" -w 2)
  let month = ($MONTHS | get ($cutoff.month - 1))
  let year = ($cutoff.year | into string | fill -a right -c "0" -w 4)
  $"BEFORE ($day)-($month)-($year)"
}

# Escapes Perl regex metacharacters and the s|...|...| delimiter in a folder pattern.
def escape-perl-pattern [text: string]: nothing -> string {
  $text | str replace --all --regex '([\\.\^\$\*\+\?\(\)\[\]\{\}\|@])' '\$1'
}

# Escapes Perl replacement metacharacters and the s|...|...| delimiter in a target folder name.
def escape-perl-replacement [text: string]: nothing -> string {
  $text | str replace --all --regex '([\\|\$@])' '\$1'
}

# Checks that a password file exists and is non-empty without exposing its contents.
def check-password-file [job_name: string, role: string, file: string]: nothing -> bool {
  if not ($file | path exists) {
    print -e $"mail-archive [($job_name)]: missing ($role) password file: ($file)"
    return false
  }

  let non_empty = try {
    (open --raw $file | into binary | bytes length) > 0
  } catch {
    false
  }

  if not $non_empty {
    print -e $"mail-archive [($job_name)]: empty or unreadable ($role) password file: ($file)"
    return false
  }

  true
}

# Builds the imapsync argument list for a single archive job.
def build-args [
  source: record
  target: record
  folders: record
  dry_run: bool
  list_folders: bool
  reference: datetime
]: nothing -> list<string> {
  let tmpdir_env = ($env.TMPDIR? | default "")
  let tmpdir = if ($tmpdir_env | is-empty) { "/tmp" } else { $tmpdir_env }

  mut args = [
    "--host1" $source.host
    "--port1" "993"
    "--ssl1"
    "--sslargs1" "SSL_verify_mode=1"
    "--user1" $source.user
    "--passfile1" $source.passwordFile
    "--host2" $target.host
    "--port2" "993"
    "--ssl2"
    "--sslargs2" "SSL_verify_mode=1"
    "--user2" $target.user
    "--passfile2" $target.passwordFile
    "--nolog"
    "--noreleasecheck"
    "--tmpdir" $tmpdir
    "--pidfile" ""
  ]

  if $list_folders {
    return ($args | append ["--justfolders" "--dry"])
  }

  $args = ($args | append ["--search1" (format-before-search $reference)])

  for entry in ($folders | transpose from to) {
    let from_escaped = (escape-perl-pattern $entry.from)
    let to_escaped = (escape-perl-replacement $entry.to)
    $args = ($args | append [
      "--folder" $entry.from
      "--regextrans2" ('s|^' + $from_escaped + '$|' + $to_escaped + '|')
    ])
  }

  $args = ($args | append ["--maxmessagespersecond" $MAX_MESSAGES_PER_SECOND])
  $args | append (if $dry_run { "--dry" } else { "--delete1" })
}

# Runs one configured archive job and returns true on success.
def run-job [
  name: string
  spec: record
  target: record
  dry_run: bool
  list_folders: bool
  reference: datetime
]: nothing -> bool {
  let source_ok = (check-password-file $name "source" $spec.source.passwordFile)
  let target_ok = (check-password-file $name "target" $target.passwordFile)
  if not ($source_ok and $target_ok) {
    return false
  }

  let args = (build-args $spec.source $target $spec.folders $dry_run $list_folders $reference)
  try {
    ^imapsync ...$args
    true
  } catch {
    print -e $"mail-archive [($name)]: imapsync failed"
    false
  }
}

# Runs configured IMAP mail archive jobs via imapsync.
def main [
  --config: path # Wrapper-supplied JSON containing configured archive jobs
  --job: string # Run only the named archive job
  --dry-run # Pass --dry to imapsync and omit --delete1
  --list-folders # List server folders via --justfolders --dry without creating folders or archiving
  --reference-date: string # Override current UTC timestamp (ISO 8601) when computing BEFORE dates
]: nothing -> nothing {
  let cfg = (open $config)
  let reference = if $reference_date != null {
    $reference_date | into datetime
  } else {
    date now
  }

  let selected = if $job != null {
    if $job not-in $cfg.jobs {
      print -e $"mail-archive: unknown job `($job)`"
      exit 1
    }
    [$job]
  } else {
    $cfg.jobs | columns | sort
  }

  mut failed = false
  for name in $selected {
    let spec = ($cfg.jobs | get $name)
    if not (run-job $name $spec $cfg.target $dry_run $list_folders $reference) {
      $failed = true
    }
  }

  if $failed {
    exit 1
  }
}
