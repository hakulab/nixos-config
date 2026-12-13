#!/usr/bin/env nu

# ==================================================================================================
# SQLite Backup Preparation
# ==================================================================================================

# Back up SQLite databases and associated files into the target staging directory.
def main [
  --config: path # Wrapper-supplied JSON describing the SQLite target layout
  target_dir: path # Staging directory to populate for Restic
] {
  let config = (open $config)

  print $"==> Backing up ($config.name) data..."

  let primary_src = ($config.dataDir | path join $config.primaryDb)
  let primary_dst = ($target_dir | path join $config.primaryDb)
  ^sqlite3 $primary_src $".backup '($primary_dst)'"

  for db in ($config.optionalDbs? | default []) {
    let src = ($config.dataDir | path join $db)
    if ($src | path type) == "file" {
      let dst = ($target_dir | path join $db)
      ^sqlite3 $src $".backup '($dst)'"
    }
  }

  for file in ($config.files? | default []) {
    let src = ($config.dataDir | path join $file.name)
    if ($src | path type) == "file" {
      ^install -m $file.mode $src ($target_dir | path join $file.name)
    }
  }

  for dir in ($config.dirs? | default []) {
    let src = ($config.dataDir | path join $dir)
    if ($src | path type) == "dir" {
      ^cp -a $src ($target_dir | path join $dir)
    }
  }

  print "==> Backup preparation complete"
}
