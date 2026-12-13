#!/usr/bin/env nu

# ==================================================================================================
# Backup Restore Wrapper
# ==================================================================================================

# Restore a Restic snapshot into a staging directory and run the target's restore command.
def main [
  --state-dir: path # Original backup state directory path inside the snapshot
  --restore-dir: path # Staging directory recreated to hold restored files
  --owner: string # System user and group owning the staging directory
  --snapshot: string # Restic snapshot ID to restore
  --command: path # Executable that imports the restored data
] {
  rm -rf $restore_dir
  (
    ^install -d $restore_dir
      -m 0700
      -o $owner
      -g $owner
  )

  print $"==> Restoring snapshot ($snapshot) from Restic..."
  (
    ^restic restore $snapshot
      --target $restore_dir
      --path $state_dir
  )

  if $command != null {
    print "==> Running restore command..."
    ^$command $restore_dir
  }

  print "==> Restore complete!"
}
