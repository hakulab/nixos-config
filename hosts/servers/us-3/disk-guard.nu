#!/usr/bin/env nu

# ==================================================================================================
# US-3 Remote-Build Disk Guard
# ==================================================================================================

def read-rust-processes []: nothing -> table {
  let result = (^ps -ww -eo pid=,comm=,args= | complete)
  if $result.exit_code != 0 {
    error make {msg: $"Failed to inspect processes: ($result.stderr | str trim)"}
  }

  $result.stdout
  | lines
  | parse --regex '^\s*(?<pid>\d+)\s+(?<comm>\S+)\s+(?<args>.*)$'
  | where {|p| $p.comm in ["cargo" "rustc" "mold"] }
}

def read-process-environ [pid: string]: nothing -> list<string> {
  let environ_path = $"/proc/($pid)/environ"
  if not ($environ_path | path exists) {
    return []
  }

  try {
    open --raw $environ_path
    | decode utf-8
    | split row (char nul)
  } catch {
    []
  }
}

def is-target-dir-active [
  dir: path
  rust_processes: table
]: nothing -> bool {
  if ($rust_processes | is-empty) {
    return false
  }

  let dir_str = ($dir | path expand)
  let env_exact = $"CARGO_TARGET_DIR=($dir_str)"
  let env_prefix = $"($env_exact)/"

  if ($rust_processes | any {|p| $p.args | str contains $dir_str }) {
    return true
  }

  for proc in $rust_processes {
    let env_entries = (read-process-environ $proc.pid)
    let matches_env = (
      $env_entries
      | any {|e| $e == $env_exact or ($e | str starts-with $env_prefix) }
    )
    if $matches_env {
      return true
    }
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

def dir-size-bytes [dir: path]: nothing -> int {
  let result = (^du -sb $dir | complete)
  if $result.exit_code != 0 {
    error make {msg: $"Failed to measure ($dir): ($result.stderr | str trim)"}
  }

  $result.stdout
  | str trim
  | split row --regex '\s+'
  | first
  | into int
}

def dir-mtime [dir: path]: nothing -> datetime {
  let dir_entry = (ls --directory $dir | first)
  let lock_file = ($dir | path join ".cargo-lock")
  if ($lock_file | path exists) {
    let lock_entry = (ls $lock_file | first)
    if $lock_entry.modified > $dir_entry.modified {
      return $lock_entry.modified
    }
  }

  $dir_entry.modified
}

def list-target-entries [target_dir: path]: nothing -> list<record> {
  if not ($target_dir | path exists) {
    return []
  }

  ls $target_dir
  | where type == "dir"
  | each {|entry|
    {
      path: $entry.name
      size: (dir-size-bytes $entry.name)
      modified: (dir-mtime $entry.name)
    }
  }
  | sort-by modified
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
  --min-free-bytes: int = 26843545600 # Minimum free space in bytes on the mount point before pruning
  --gc-older-than: string = "1d" # Retention age passed to nix-collect-garbage on low free space
  --mount-point: path = "/" # Filesystem mount point to check for free space
] {
  let entries = (list-target-entries $target_dir)
  mut total_bytes = ($entries | get size | append 0 | math sum)
  mut remaining: list<record> = []
  mut rust_processes: oneof<table, nothing> = null

  if $total_bytes > $max_target_bytes {
    $rust_processes = (read-rust-processes)

    for entry in $entries {
      if $total_bytes <= $max_target_bytes {
        $remaining = ($remaining | append $entry)
        continue
      }

      if (is-target-dir-active $entry.path $rust_processes) {
        print --stderr $"Skipping active target directory ($entry.path)"
        $remaining = ($remaining | append $entry)
        continue
      }

      print --stderr $"Evicting ($entry.path) \(($entry.size) bytes, cap ($max_target_bytes)\)"
      rm --recursive --force $entry.path
      $total_bytes = ($total_bytes - $entry.size)
    }
  } else {
    $remaining = $entries
  }

  let free_bytes = (read-free-bytes $mount_point)
  if $free_bytes < $min_free_bytes {
    print --stderr $"Low space on ($mount_point): ($free_bytes) bytes \(min ($min_free_bytes)\)"

    if ($remaining | is-not-empty) {
      let processes = if $rust_processes == null {
        read-rust-processes
      } else {
        $rust_processes
      }

      for entry in $remaining {
        if (is-target-dir-active $entry.path $processes) {
          print --stderr $"Skipping active target directory ($entry.path)"
          continue
        }

        print --stderr $"Pruning ($entry.path) \(($entry.size) bytes\) due to low disk space"
        rm --recursive --force $entry.path
      }
    }

    print --stderr $"Running nix-collect-garbage --delete-older-than ($gc_older_than)"
    let gc_result = (^nix-collect-garbage --delete-older-than $gc_older_than | complete)
    if $gc_result.exit_code != 0 {
      error make {msg: $"nix-collect-garbage failed: ($gc_result.stderr | str trim)"}
    }
  }
}
