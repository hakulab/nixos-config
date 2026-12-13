#!/usr/bin/env nu

# ==================================================================================================
# PostgreSQL Backup Preparation
# ==================================================================================================

# Dump a PostgreSQL database and optional Redis snapshot into the target staging directory.
def main [
  --config: path # Wrapper-supplied JSON describing the PostgreSQL and optional Redis target
  target_dir: path # Staging directory to populate for Restic
] {
  let config = (open $config)

  print "==> Dumping PostgreSQL database..."
  let sql_file = ($target_dir | path join $"($config.dbName).sql")
  ^runuser -u postgres -- pg_dump -d $config.dbName o> $sql_file

  if $config.redis? != null {
    print "==> Creating Redis data archive..."
    let rdb_file = ($target_dir | path join "dump.rdb")
    let tgz_file = ($target_dir | path join "redis_data.tgz")

    (
      ^redis-cli
        -s $config.redis.socket
        --rdb $rdb_file
    )
    (
      ^tar -czf $tgz_file
        -C $target_dir
        "dump.rdb"
    )
    rm -f $rdb_file
  }

  print "==> Backup preparation complete"
}
