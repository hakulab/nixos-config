#!/usr/bin/env nu

# ==================================================================================================
# SQLite Backup Restore
# ==================================================================================================

# Clear stale WAL sidecars and install a restored SQLite database file.
def restore-db [
  src_dir: path
  data_dir: path
  db: string
] {
  rm -f ($data_dir | path join $"($db)-shm") ($data_dir | path join $"($db)-wal")
  ^install -m 0640 ($src_dir | path join $db) ($data_dir | path join $db)
}

# Restore SQLite databases and associated files from a Restic restore directory.
def main [
  --config: path # Wrapper-supplied JSON describing the SQLite target layout
  target_dir: path # Restic restore directory containing the snapshot tree
] {
  let config = (open $config)
  let src_dir = ($target_dir | path join ($config.stateDir | str trim --left --char "/"))
  let primary_src = ($src_dir | path join $config.primaryDb)

  if ($primary_src | path type) != "file" {
    if ($config.failOnMissing? | default false) {
      print --stderr $"($config.primaryDb) not found in backup, aborting ($config.name) restore"
      exit 1
    }

    print $"($config.primaryDb) not found in backup, skipping ($config.name) restore"
    return
  }

  print $"==> Restoring ($config.name) data..."

  ^install -dm0750 $config.dataDir
  restore-db $src_dir $config.dataDir $config.primaryDb

  for db in ($config.optionalDbs? | default []) {
    if ($src_dir | path join $db | path type) == "file" {
      restore-db $src_dir $config.dataDir $db
    }
  }

  for file in ($config.files? | default []) {
    let src = ($src_dir | path join $file.name)
    if ($src | path type) == "file" {
      ^install -m $file.mode $src ($config.dataDir | path join $file.name)
    }
  }

  for dir in ($config.dirs? | default []) {
    let src = ($src_dir | path join $dir)
    if ($src | path type) == "dir" {
      let dst = ($config.dataDir | path join $dir)
      rm -rf $dst
      ^cp -a $src $dst
    }
  }

  if $config.owner? != null {
    ^chown -R $config.owner $config.dataDir
  }
}
