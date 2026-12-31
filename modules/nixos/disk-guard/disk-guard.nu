#!/usr/bin/env nu

# ==================================================================================================
# Remote-Build Disk Guard
# ==================================================================================================

def dir-size-bytes [dir: path]: nothing -> oneof<int, nothing> {
  let result = (^du -sb $dir | complete)
  if $result.exit_code != 0 {
    print --stderr $"Warning: skipping ($dir), du failed: ($result.stderr | str trim)"
    return null
  }

  $result.stdout
  | str trim
  | split row --regex '\s+'
  | first
  | into int
}

def dir-mtime [
  dir: path
  dir_modified: datetime
]: nothing -> datetime {
  let lock_file = ($dir | path join ".cargo-lock")
  if ($lock_file | path exists) {
    let lock_entry = (ls $lock_file | first)
    if $lock_entry.modified > $dir_modified {
      return $lock_entry.modified
    }
  }

  $dir_modified
}

def list-target-entries [target_dir: path]: nothing -> list<record> {
  if not ($target_dir | path exists) {
    return []
  }

  ls $target_dir
  | where type == "dir"
  | each {|entry|
    let size = (dir-size-bytes $entry.name)
    if $size == null {
      null
    } else {
      {
        path: $entry.name
        size: $size
        modified: (dir-mtime $entry.name $entry.modified)
      }
    }
  }
  | compact
  | sort-by modified
}

def is-rust-build-comm [comm: string]: nothing -> bool {
  ($comm | str starts-with "cargo") or (
    $comm in ["rustc" "mold" "clippy-driver" "rustdoc" "sccache"]
  )
}

def read-target-dir-env [
  pid: string
  proc_dir: path
]: nothing -> oneof<string, nothing> {
  let environ_path = ($proc_dir | path join $pid "environ")
  if not ($environ_path | path exists) {
    return null
  }

  try {
    let matched = (
      open --raw $environ_path
      | decode utf-8
      | split row (char nul)
      | where {|e| $e | str starts-with "CARGO_TARGET_DIR=" }
      | first
    )
    if $matched == null {
      null
    } else {
      $matched | str replace "CARGO_TARGET_DIR=" "" | str trim --right --char "/"
    }
  } catch {
    null
  }
}

def read-rust-processes [proc_dir: path]: nothing -> table {
  let result = (^ps -ww -eo pid=,comm=,args= | complete)
  if $result.exit_code != 0 {
    error make {msg: $"Failed to inspect processes: ($result.stderr | str trim)"}
  }

  $result.stdout
  | lines
  | parse --regex '^\s*(?<pid>\d+)\s+(?<comm>\S+)\s+(?<args>.*)$'
  | where {|p| is-rust-build-comm $p.comm }
  | insert target_dir {|p| read-target-dir-env $p.pid $proc_dir }
}

def is-target-dir-active [
  dir: path
  rust_processes: table
]: nothing -> bool {
  let dir_str = ($dir | path expand | str trim --right --char "/")
  let dir_prefix = $"($dir_str)/"

  let matches_args = (
    $rust_processes
    | any {|p|
      ($p.args | str contains $dir_prefix) or (
        $p.args | str ends-with $dir_str
      ) or (
        $p.args | str contains $"($dir_str) "
      )
    }
  )
  if $matches_args {
    return true
  }

  let matches_env = (
    $rust_processes
    | any {|p|
      $p.target_dir != null and (
        $p.target_dir == $dir_str or ($p.target_dir | str starts-with $dir_prefix)
      )
    }
  )
  if $matches_env {
    return true
  }

  let lock_file = ($dir | path join ".cargo-lock")
  if ($lock_file | path exists) {
    let fuser_result = (^fuser $lock_file | complete)
    if $fuser_result.exit_code == 0 {
      return true
    }
  }

  false
}

def evict-to-cap [
  entries: list<record>
  cap_bytes: int
  proc_dir: path
  reason: string
]: nothing -> list<record> {
  mut total_bytes = ($entries | get size | append 0 | math sum)
  if $total_bytes <= $cap_bytes {
    return $entries
  }

  let rust_processes = (read-rust-processes $proc_dir)
  mut kept: list<record> = []

  for entry in $entries {
    if $total_bytes <= $cap_bytes {
      $kept = ($kept | append $entry)
      continue
    }

    if (is-target-dir-active $entry.path $rust_processes) {
      print --stderr $"Skipping active target directory ($entry.path)"
      continue
    }

    print --stderr $"Evicting ($entry.path) \(($entry.size) bytes, ($reason)\)"
    rm --recursive --force $entry.path
    $total_bytes = ($total_bytes - $entry.size)
  }

  $kept
}

def read-free-bytes [mount_point: path]: nothing -> int {
  let result = (
    ^df $mount_point
      --output=avail
      --block-size=1
    | complete
  )
  if $result.exit_code != 0 {
    error make {msg: $"Failed to check free space on ($mount_point): ($result.stderr | str trim)"}
  }

  $result.stdout
  | lines
  | last
  | str trim
  | into int
}

# Cap the shared Cargo target cache and reclaim disk space when root free space drops low.
def main [
  --target-dir: path # Directory holding per-repo Cargo target subdirectories
  --max-target-bytes: int = 17179869184 # Maximum total size in bytes for the target directory
  --min-free-bytes: int = 26843545600 # Minimum free space in bytes before pruning
  --mount-point: path = "/" # Filesystem mount point to check for free space
  --proc-dir: path = "/proc" # Path to the procfs mount
] {
  let entries = (list-target-entries $target_dir)
  let kept = (evict-to-cap $entries $max_target_bytes $proc_dir $"cap ($max_target_bytes)")

  let free_bytes = (read-free-bytes $mount_point)
  if $free_bytes < $min_free_bytes {
    print --stderr $"Low space on ($mount_point): ($free_bytes) bytes \(min ($min_free_bytes)\)"

    evict-to-cap $kept 0 $proc_dir "low disk space" | ignore

    print --stderr "Starting nh-clean.service"
    let gc_result = (^systemctl start nh-clean.service | complete)
    if $gc_result.exit_code != 0 {
      error make {msg: $"Failed to start nh-clean.service: ($gc_result.stderr | str trim)"}
    }
  }
}
