#!/usr/bin/env nu

# ==================================================================================================
# GitHub Actions Runner Job Hook
# ==================================================================================================

use common.nu [
  clear-dir-contents
  dir-size-mb
  disk-usage-pct
]

def log [
  phase: string
  msg: string
]: nothing -> nothing {
  print $"[job-($phase)] ($msg)"
}

def clear-dir-and-log [
  dir: path
  log_fn: closure
]: nothing -> nothing {
  let size_mb = (dir-size-mb $dir)
  clear-dir-contents $dir $log_fn
  let suffix = if $size_mb != null {
    $" \(reclaimed ~($size_mb) MiB\)"
  } else {
    ""
  }
  do $log_fn $"Cleared ($dir)($suffix)"
}

def resolve-contained-path [
  parent: path
  child: path
]: nothing -> oneof<string, nothing> {
  let real_parent = (
    try {
      $parent | path expand --strict
    } catch {
      return null
    }
  )

  let real_child = (
    try {
      $child | path expand --strict
    } catch {
      return null
    }
  )

  let prefix = $"($real_parent | str trim --right --char '/')/"
  if $real_child != $real_parent and ($real_child | str starts-with $prefix) {
    $real_child
  } else {
    null
  }
}

def clean-workspace [
  phase: string
  work_dir: string
  workspace_dir: string
]: nothing -> nothing {
  if ($workspace_dir | is-empty) or (($workspace_dir | path type) != "dir") {
    return
  }

  if ($work_dir | is-empty) or (($work_dir | path type) != "dir") {
    log $phase "Warning: skipping workspace cleanup without valid GITHUB_RUNNER_WORK_DIR"
    return
  }

  # Guard against wiping workDir itself (which holds NixOS symlinks like _diag and .runner).
  let real_workspace = (resolve-contained-path $work_dir $workspace_dir)
  if $real_workspace == null {
    log $phase $"Warning: refusing to clear ($workspace_dir) outside ($work_dir)"
    return
  }

  clear-dir-and-log $real_workspace {|msg| log $phase $msg }
}

def clean-cargo-caches [
  phase: string
  cargo_home: string
  target_dir: string
  max_target_mb: int
  max_disk_pct: int
]: nothing -> nothing {
  if ($target_dir | is-empty) or (($target_dir | path type) != "dir") {
    return
  }

  let target_mb = (dir-size-mb $target_dir)
  if $target_mb == null {
    log $phase $"Warning: failed to measure size of ($target_dir)"
    return
  }

  let disk_pct = (disk-usage-pct $target_dir)
  if $disk_pct == null {
    log $phase $"Warning: failed to measure filesystem usage for ($target_dir)"
    return
  }

  if $target_mb > $max_target_mb or $disk_pct >= $max_disk_pct {
    clear-dir-contents $target_dir {|msg| log $phase $msg }
    log $phase $"Cleared ($target_dir) \(reclaimed ~($target_mb) MiB, disk usage was ($disk_pct)%\)"

    if $disk_pct >= $max_disk_pct and ($cargo_home | is-not-empty) {
      for subdir in [
        ($cargo_home | path join "registry/cache")
        ($cargo_home | path join "registry/src")
      ] {
        if ($subdir | path type) == "dir" {
          clear-dir-and-log $subdir {|msg| log $phase $msg }
        }
      }
    }
  } else {
    log $phase $"Kept ($target_dir) \(($target_mb) MiB / ($max_target_mb) MiB cap, disk usage ($disk_pct)% / ($max_disk_pct)% max\)"
  }
}

# Best-effort workspace and Cargo cache cleanup for GitHub Actions runner job hooks.
def main [
  --phase: string = "completed" # Runner hook phase (started or completed)
  --max-target-mb: int = 18432 # Per-slot CARGO_TARGET_DIR cap in MiB
  --max-disk-pct: int = 75 # Filesystem usage percentage threshold
] {
  let cargo_home = ($env.CARGO_HOME? | default "")
  let target_dir = ($env.CARGO_TARGET_DIR? | default "")
  let work_dir = ($env.GITHUB_RUNNER_WORK_DIR? | default "")
  let workspace_dir = ($env.GITHUB_WORKSPACE? | default "")

  if $phase == "completed" {
    clean-workspace $phase $work_dir $workspace_dir
  }

  clean-cargo-caches $phase $cargo_home $target_dir $max_target_mb $max_disk_pct
}
