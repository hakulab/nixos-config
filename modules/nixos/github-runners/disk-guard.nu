#!/usr/bin/env nu

# ==================================================================================================
# GitHub Actions Runner Disk Guard
# ==================================================================================================

use common.nu [
  clear-dir-contents
  dir-size-mb
  disk-usage-pct
  resolve-contained-path
]

const ACTIVE_COMMS = [
  "Runner.Worker"
  "cargo"
  "rustc"
]

def log [msg: string]: nothing -> nothing {
  print $"[disk-guard] ($msg)"
}

def slot-is-active [
  slot_name: string
  cgroup_root: path
  proc_dir: path
]: nothing -> bool {
  let unit = $"github-runner-($slot_name).service"
  let cg_res = (
    ^systemctl show $unit
      --property=ControlGroup
      --value
    | complete
  )
  if $cg_res.exit_code != 0 {
    log $"Warning: systemctl show failed for ($unit), assuming active"
    return true
  }

  let cgroup = ($cg_res.stdout | str trim | str trim --left --char "/")
  if ($cgroup | is-empty) {
    return false
  }

  let cgroup_dir = ($cgroup_root | path join $cgroup)
  if not ($cgroup_dir | path exists) {
    return false
  }

  let procs_res = (
    ^find $cgroup_dir
      -name "cgroup.procs"
      -exec cat "{}" "+"
    | complete
  )
  if $procs_res.exit_code != 0 {
    log $"Warning: failed to read cgroup.procs for ($unit), assuming active"
    return true
  }

  for pid in ($procs_res.stdout | lines | where {|p| $p | is-not-empty }) {
    let comm_path = ($proc_dir | path join $pid "comm")
    if ($comm_path | path exists) {
      let comm = (
        try {
          open --raw $comm_path | into string | str trim
        } catch {
          ""
        }
      )
      if $comm in $ACTIVE_COMMS {
        return true
      }
    }

    let cmdline_path = ($proc_dir | path join $pid "cmdline")
    if ($cmdline_path | path exists) {
      let cmdline = (
        try {
          open --raw $cmdline_path
          | decode utf-8
          | str replace --all (char nul) " "
        } catch {
          ""
        }
      )
      if ($cmdline | str contains "Runner.Worker") {
        return true
      }
    }
  }

  false
}

def enforce-global-target-cap [
  cargo_target_root: path
  max_target_mb: int
  cgroup_root: path
  proc_dir: path
]: nothing -> nothing {
  if ($cargo_target_root | path type) != "dir" {
    return
  }

  let initial_mb = (dir-size-mb $cargo_target_root)
  if $initial_mb == null {
    log $"Warning: failed to measure size of ($cargo_target_root)"
    return
  }

  mut total_mb: int = $initial_mb

  if $total_mb <= $max_target_mb {
    log $"Global target cache within cap \(($total_mb) MiB / ($max_target_mb) MiB\)"
    return
  }

  log (
    $"Global target cache exceeds cap \(($total_mb) MiB > ($max_target_mb) MiB\), "
    + "evicting oldest inactive slots"
  )

  let slots = (
    ls $cargo_target_root
    | where type == "dir"
    | sort-by modified
  )

  for entry in $slots {
    if $total_mb <= $max_target_mb {
      break
    }

    let slot_dir = $entry.name
    let slot_mb = (dir-size-mb $slot_dir)
    if $slot_mb == null or $slot_mb <= 0 {
      continue
    }

    let slot_name = ($slot_dir | path basename)
    if (slot-is-active $slot_name $cgroup_root $proc_dir) {
      log $"Skipping active slot ($slot_name)"
      continue
    }

    clear-dir-contents $slot_dir {|msg| log $msg }
    $total_mb = if $total_mb > $slot_mb { $total_mb - $slot_mb } else { 0 }
    log $"Evicted ($slot_dir) \(reclaimed ~($slot_mb) MiB, estimated remaining ~($total_mb) MiB\)"
  }
}

def prune-cargo-registries [
  cargo_home_root: path
  root_disk_path: path
  max_disk_pct: int
  cgroup_root: path
  proc_dir: path
]: nothing -> nothing {
  if ($cargo_home_root | path type) != "dir" {
    return
  }

  let disk_pct = (disk-usage-pct $root_disk_path)
  if $disk_pct == null {
    log $"Warning: failed to measure filesystem usage for ($root_disk_path)"
    return
  }

  if $disk_pct < $max_disk_pct {
    log $"Root disk usage below threshold \(($disk_pct)% / ($max_disk_pct)%\)"
    return
  }

  log $"Root disk usage at ($disk_pct)% \(>= ($max_disk_pct)%\), pruning inactive Cargo registry caches"

  let slots = (
    ls $cargo_home_root
    | where type == "dir"
  )

  for entry in $slots {
    let slot_dir = $entry.name
    let slot_name = ($slot_dir | path basename)
    let registry_dir = ($slot_dir | path join "registry")
    let registry_type = ($registry_dir | path type)

    if $registry_type == "symlink" {
      log $"Warning: refusing to clear ($registry_dir) \(symlink\)"
      continue
    }
    if $registry_type != "dir" {
      continue
    }
    if (slot-is-active $slot_name $cgroup_root $proc_dir) {
      log $"Skipping registry prune for active slot ($slot_name)"
      continue
    }

    for subdir in [
      ($registry_dir | path join "cache")
      ($registry_dir | path join "src")
    ] {
      let subdir_type = ($subdir | path type)
      if $subdir_type == "symlink" {
        log $"Warning: refusing to clear ($subdir) \(symlink\)"
        continue
      }
      if $subdir_type != "dir" {
        continue
      }

      let real_subdir = (resolve-contained-path $slot_dir $subdir)
      if $real_subdir == null {
        log $"Warning: refusing to clear ($subdir) outside ($slot_dir)"
        continue
      }

      let subdir_mb = (dir-size-mb $real_subdir)
      if (slot-is-active $slot_name $cgroup_root $proc_dir) {
        log $"Skipping registry prune for active slot ($slot_name)"
        break
      }

      clear-dir-contents $real_subdir {|msg| log $msg }
      let suffix = if $subdir_mb != null {
        $" \(reclaimed ~($subdir_mb) MiB\)"
      } else {
        ""
      }
      log $"Cleared ($real_subdir)($suffix)"
    }
  }
}

# Enforce global Cargo target cap and prune inactive Cargo registries under disk pressure.
def main [
  --cargo-target-root: path = "/var/lib/github-runners/cargo-target" # Root of per-slot target dirs
  --cargo-home-root: path = "/var/lib/github-runners/cargo-home" # Root of per-slot Cargo home dirs
  --max-target-mb: int = 18432 # Global Cargo target cap in MiB
  --max-disk-pct: int = 70 # Root disk usage percentage threshold for registry pruning
  --root-disk-path: path = "/" # Path used to measure root filesystem usage
  --cgroup-root: path = "/sys/fs/cgroup" # Path to the cgroup v2 hierarchy
  --proc-dir: path = "/proc" # Path to the procfs mount
] {
  enforce-global-target-cap $cargo_target_root $max_target_mb $cgroup_root $proc_dir
  prune-cargo-registries $cargo_home_root $root_disk_path $max_disk_pct $cgroup_root $proc_dir
}
