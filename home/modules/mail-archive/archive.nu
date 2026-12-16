#!/usr/bin/env nu

# ==================================================================================================
# IMAP Mail Archive Runner
# ==================================================================================================
# Archives old IMAP messages by running imapsync for each configured job. Continues across jobs if
# one fails and exits non-zero at the end when any job fails.
# ==================================================================================================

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

# Formats an RFC 3501 IMAP BEFORE search clause for messages older than `min_age_days`.
def format-before-search [reference: datetime, min_age_days: int]: nothing -> string {
  let cutoff = ($reference - ($min_age_days * 1day) | date to-timezone utc | into record)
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
  spec: record
  dry_run: bool
  list_folders: bool
  reference: datetime
]: nothing -> list<string> {
  let tmpdir_env = ($env.TMPDIR? | default "")
  let tmpdir = if ($tmpdir_env | is-empty) { "/tmp" } else { $tmpdir_env }

  mut args = [
    "--host1" $spec.source.host
    "--port1" ($spec.source.port | into string)
    "--ssl1"
    "--sslargs1" "SSL_verify_mode=1"
    "--user1" $spec.source.user
    "--passfile1" $spec.source.passwordFile
    "--host2" $spec.target.host
    "--port2" ($spec.target.port | into string)
    "--ssl2"
    "--sslargs2" "SSL_verify_mode=1"
    "--user2" $spec.target.user
    "--passfile2" $spec.target.passwordFile
    "--nolog"
    "--noreleasecheck"
    "--tmpdir" $tmpdir
    "--pidfile" ""
  ]

  if $list_folders {
    $args = ($args | append ["--justfolders" "--dry"])
  } else {
    $args = ($args | append ["--search1" (format-before-search $reference $spec.minAgeDays)])

    for folder in $spec.folders {
      let from_escaped = (escape-perl-pattern $folder.from)
      let to_escaped = (escape-perl-replacement $folder.to)

      if $folder.recursive {
        $args = ($args | append [
          "--folderrec" $folder.from
          "--regextrans2" ('s|^' + $from_escaped + '(?=/|$)|' + $to_escaped + '|')
        ])
      } else {
        $args = ($args | append [
          "--folder" $folder.from
          "--regextrans2" ('s|^' + $from_escaped + '$|' + $to_escaped + '|')
        ])
      }
    }

    if $spec.maxMessagesPerSecond != null {
      $args = ($args | append [
        "--maxmessagespersecond" ($spec.maxMessagesPerSecond | into string)
      ])
    }

    if $dry_run {
      $args = ($args | append "--dry")
    } else if $spec.deleteSource {
      $args = ($args | append "--delete1")
    }
  }

  $args | append $spec.extraArgs
}

# Runs one configured archive job and returns true on success.
def run-job [
  name: string
  spec: record
  dry_run: bool
  list_folders: bool
  reference: datetime
]: nothing -> bool {
  let source_ok = (check-password-file $name "source" $spec.source.passwordFile)
  let target_ok = (check-password-file $name "target" $spec.target.passwordFile)
  if not ($source_ok and $target_ok) {
    return false
  }

  let args = (build-args $spec $dry_run $list_folders $reference)
  let ok = try {
    ^imapsync ...$args
    true
  } catch {
    print -e $"mail-archive [($name)]: imapsync failed"
    false
  }

  $ok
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
    if not (run-job $name $spec $dry_run $list_folders $reference) {
      $failed = true
    }
  }

  if $failed {
    exit 1
  }
}
