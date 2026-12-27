#!/usr/bin/env nu

# ==================================================================================================
# Backup Preparation Wrapper
# ==================================================================================================

# Prepare a target's staging directory, run its prepare command, and fix ownership.
def main [
  --state-dir: path # Target staging directory to prepare before backing up
  --owner: string # System user and group owning the staging directory
  --command: path # Executable that populates the staging directory
  --keep-state # Preserve existing state directory contents across runs
] {
  if not $keep_state {
    rm -rf $state_dir
  }
  (
    ^install -d $state_dir
      -m 0700
      -o $owner
      -g $owner
  )

  ^$command $state_dir

  ^chown -R $"($owner):($owner)" $state_dir
}
