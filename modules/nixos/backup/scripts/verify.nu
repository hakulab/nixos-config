#!/usr/bin/env nu

# ==================================================================================================
# Backup Verification Wrapper
# ==================================================================================================
# Verifies a Restic backup repository and restores the latest snapshot into an isolated temporary
# directory for target-specific verification, always cleaning up temporary files on exit.
# ==================================================================================================

def fail-command [label: string, result: record]: nothing -> error {
  let detail = ($"($result.stdout)\n($result.stderr)" | str trim)
  if ($detail | is-empty) {
    error make {msg: $"($label) failed with exit ($result.exit_code)"}
  }
  error make {msg: $"($label) failed with exit ($result.exit_code): ($detail)"}
}

# Verify a Restic repository and run the target verifier against the latest restored snapshot.
def main [
  --target: string # Backup target name for status messages
  --path: string # Absolute path inside the snapshot to restore and verify
  --command: path # Executable that validates the restored backup directory
] {
  let work_dir = (mktemp -d)

  try {
    ^chmod 700 $work_dir

    let cache_dir = ($work_dir | path join "cache")
    let restore_dir = ($work_dir | path join "restore")
    mkdir $cache_dir $restore_dir

    with-env {RESTIC_CACHE_DIR: $cache_dir} {
      print $"==> Checking Restic repository for ($target)..."
      let check = (^restic check --read-data | complete)
      if $check.exit_code != 0 {
        fail-command "restic check" $check
      }

      print $"==> Restoring latest snapshot for ($target)..."
      let restore = (
        ^restic restore "latest"
          --target $restore_dir
          --path $path
        | complete
      )
      if $restore.exit_code != 0 {
        fail-command "restic restore" $restore
      }
    }

    let restored_dir = ($restore_dir | path join ($path | str trim --left --char "/"))
    if ($restored_dir | path type) != "dir" {
      error make {msg: $"Restored directory not found: ($restored_dir)"}
    }

    print $"==> Running verifier for ($target)..."
    let verified = (^$command $restored_dir | complete)
    if $verified.exit_code != 0 {
      fail-command "Verifier" $verified
    }

    let verifier_output = ($verified.stdout | str trim)
    if ($verifier_output | is-not-empty) {
      print $verifier_output
    }

    print $"==> Verification passed for ($target)"
  } catch {|err|
    rm -rf $work_dir
    error make $err
  }

  rm -rf $work_dir
}
