#!/usr/bin/env nu

# ==================================================================================================
# Darwin Restic Backup Runner
# ==================================================================================================

def load-env-file [file: path]: nothing -> record {
  let raw = try {
    open --raw $file | into string
  } catch {
    error make {msg: $"Failed to read environment file: ($file)"}
  }

  if ($raw | str trim | is-empty) {
    error make {msg: $"Environment file is empty: ($file)"}
  }

  mut vars = {}
  for line in ($raw | lines) {
    let trimmed = ($line | str trim)
    if ($trimmed | is-empty) or ($trimmed | str starts-with "#") {
      continue
    }

    let parts = ($trimmed | split row --number 2 "=")
    if ($parts | length) != 2 or ($parts.0 | str trim | is-empty) {
      error make {msg: $"Malformed line in environment file: ($file)"}
    }

    let key = ($parts.0 | str trim)
    let raw_val = $parts.1
    let quoted = (
      (($raw_val | str starts-with '"') and ($raw_val | str ends-with '"'))
      or (($raw_val | str starts-with "'") and ($raw_val | str ends-with "'"))
    )
    let val = if $quoted and ($raw_val | str length) >= 2 {
      $raw_val | str substring 1..<-1
    } else {
      $raw_val
    }

    $vars = ($vars | upsert $key $val)
  }

  $vars
}

def echo-output [result: record]: nothing -> list<string> {
  if ($result.stdout | is-not-empty) {
    print --no-newline $result.stdout
  }
  if ($result.stderr | is-not-empty) {
    print --stderr --no-newline $result.stderr
  }

  ($result.stdout | lines) ++ ($result.stderr | lines)
}

def run-restic [cfg: record]: nothing -> record {
  mut diag: list<string> = []

  let probe = (^restic cat config | complete)
  mut steps = [
    {
      name: "backup"
      args: (["backup"] ++ $cfg.extraBackupArgs ++ ["--"] ++ $cfg.paths)
    }
    {
      name: "forget"
      args: (["forget" "--prune"] ++ $cfg.pruneOpts)
    }
  ]

  if $probe.exit_code == 10 {
    $steps = (
      [
        {
          name: "init"
          args: ["init"]
        }
      ]
      ++ $steps
    )
  } else if $probe.exit_code != 0 {
    $diag = ($diag | append (echo-output $probe))
    return {
      diag: $diag
      err: {msg: $"restic cat config failed with exit ($probe.exit_code)"}
    }
  }

  for step in $steps {
    let result = (^restic ...$step.args | complete)
    $diag = ($diag | append (echo-output $result))

    if $result.exit_code != 0 {
      return {
        diag: $diag
        err: {msg: $"restic ($step.name) failed with exit ($result.exit_code)"}
      }
    }
  }

  {
    diag: $diag
    err: null
  }
}

def send-heartbeat [heartbeat: record, --failed, --body: string]: nothing -> nothing {
  let proxy_env = if ($heartbeat.proxy? | default "" | is-not-empty) {
    {
      ALL_PROXY: $heartbeat.proxy
      all_proxy: $heartbeat.proxy
      HTTPS_PROXY: $heartbeat.proxy
      https_proxy: $heartbeat.proxy
    }
  } else {
    {}
  }

  with-env $proxy_env {
    if $failed {
      let hb = (
        ($body | default "")
        | ^$heartbeat.command
          --url-file $heartbeat.urlFile
          --failed
          --stdin
        | complete
      )
      if $hb.exit_code != 0 {
        let detail = ($hb.stderr | str trim)
        print --stderr $"Warning: failure heartbeat exited ($hb.exit_code): ($detail)"
      }
    } else {
      ^$heartbeat.command --url-file $heartbeat.urlFile
    }
  }
}

# Run a Restic backup target and report status to an optional heartbeat endpoint.
def main [
  --config: path # Path to the JSON backup configuration file
]: nothing -> nothing {
  let cfg = (open $config)

  let outcome = try {
    let file_env = if $cfg.environmentFile != null {
      load-env-file $cfg.environmentFile
    } else {
      {}
    }

    let restic_env = (
      $file_env
      | merge {
        RESTIC_REPOSITORY: $cfg.repository
        RESTIC_PASSWORD_FILE: $cfg.passwordFile
        RESTIC_CACHE_DIR: $cfg.cacheDir
      }
    )

    with-env $restic_env { run-restic $cfg }
  } catch {|e|
    {
      diag: []
      err: $e
    }
  }

  if $outcome.err != null {
    if $cfg.heartbeat != null {
      let tail = ($outcome.diag | last 100 | str join "\n")
      let body = if ($tail | is-empty) {
        $"Backup target '($cfg.name)' failed: ($outcome.err.msg)\n"
      } else {
        $"Backup target '($cfg.name)' failed: ($outcome.err.msg)\n($tail)\n"
      }

      send-heartbeat $cfg.heartbeat --failed --body $body
    }

    error make $outcome.err
  }

  if $cfg.heartbeat != null {
    send-heartbeat $cfg.heartbeat
  }
}
