#!/usr/bin/env nu

# ==================================================================================================
# IMAP Mail Archive Runner
# ==================================================================================================
# Archives old IMAP messages by running imapsync for each configured job. Continues across jobs if
# one fails and exits non-zero at the end when any job fails.
# ==================================================================================================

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
]: nothing -> list<string> {
  mut args = [
    "--host1" $spec.source.host
    "--port1" ($spec.source.port | into string)
    "--ssl1"
    "--user1" $spec.source.user
    "--passfile1" $spec.source.passwordFile
    "--host2" $spec.target.host
    "--port2" ($spec.target.port | into string)
    "--ssl2"
    "--user2" $spec.target.user
    "--passfile2" $spec.target.passwordFile
    "--nolog"
  ]

  if $list_folders {
    $args = ($args | append ["--justfolders" "--dry"])
  } else {
    $args = ($args | append ["--minage" ($spec.minAgeDays | into string)])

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
]: nothing -> bool {
  let source_ok = (check-password-file $name "source" $spec.source.passwordFile)
  let target_ok = (check-password-file $name "target" $spec.target.passwordFile)
  if not ($source_ok and $target_ok) {
    return false
  }

  let args = (build-args $spec $dry_run $list_folders)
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
]: nothing -> nothing {
  let cfg = (open $config)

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
    if not (run-job $name $spec $dry_run $list_folders) {
      $failed = true
    }
  }

  if $failed {
    exit 1
  }
}
