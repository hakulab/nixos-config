#!/usr/bin/env nu

# ==================================================================================================
# PostgreSQL Backup Restore
# ==================================================================================================

# Restore a PostgreSQL database, optional Redis data, and optional local data directory.
def main [
  --config: path # Wrapper-supplied JSON describing the PostgreSQL, Redis, and data targets
  target_dir: path # Restic restore directory containing the snapshot tree
] {
  let config = (open $config)
  let src_dir = ($target_dir | path join ($config.stateDir | str trim --left --char "/"))

  let sql_name = $"($config.dbName).sql"
  let sql_file = ($src_dir | path join $sql_name)
  if ($sql_file | path type) == "file" {
    print "==> Restoring PostgreSQL database..."

    ^runuser -u postgres -- dropdb --if-exists $config.dbName
    ^runuser -u postgres -- createdb -O $config.dbOwner $config.dbName
    (
      open --raw $sql_file
      | ^runuser -u postgres --
        psql
          -d $config.dbName
          -v "ON_ERROR_STOP=1"
    )
  } else {
    print $"($sql_name) not found in backup, skipping database restore"
  }

  if $config.redis? != null {
    let redis_tgz = ($src_dir | path join "redis_data.tgz")
    if ($redis_tgz | path type) == "file" {
      print "==> Restoring Redis data..."

      mkdir $config.redis.stateDir
      (
        ^tar -xzf $redis_tgz
          -C $config.redis.stateDir
          --no-same-owner
      )
      ^chown -R $"($config.redis.user):($config.redis.group)" $config.redis.stateDir

      let rdb_file = ($config.redis.stateDir | path join "dump.rdb")
      if ($rdb_file | path exists) {
        ^chmod 600 $rdb_file
      }
    } else {
      print "redis_data.tgz not found in backup, skipping Redis restore"
    }
  }

  if $config.dataDir? != null {
    let label = $config.dataDir.label
    let backup_data_dir = (
      $target_dir | path join ($config.dataDir.path | str trim --left --char "/")
    )
    if ($backup_data_dir | path type) == "dir" {
      print $"==> Restoring ($label) local data..."

      ^cp -a $"($backup_data_dir)/." $"($config.dataDir.path)/"
      ^chown -R $config.dataDir.owner $config.dataDir.path
    } else {
      print $"($label) data directory not found in backup, skipping local data restore"
    }
  }
}
