#!/usr/bin/env nu

# ==================================================================================================
# GitHub Actions Runner Disk Guard Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "disk-guard.nu")

def make-ctx [
  --du-map: record = {}
  --cgroup-map: record = {}
  --df-pct: int = 40
  --df-exit: int = 0
  --systemctl-exit: int = 0
  --create-roots
]: nothing -> record {
  let root = (mktemp -d | path expand --strict)
  let target_root = ($root | path join "cargo-target")
  let home_root = ($root | path join "cargo-home")
  let cgroup_root = ($root | path join "cgroup")
  let proc_dir = ($root | path join "proc")
  let du_file = ($root | path join "du.json")
  let cgroup_file = ($root | path join "cgroups.json")

  if $create_roots {
    mkdir $target_root
    mkdir $home_root
  }
  mkdir $cgroup_root
  mkdir $proc_dir

  ($du_map | to json) | save --raw $du_file
  ($cgroup_map | to json) | save --raw $cgroup_file

  {
    root: $root
    target_root: $target_root
    home_root: $home_root
    cgroup_root: $cgroup_root
    proc_dir: $proc_dir
    du_file: $du_file
    cgroup_file: $cgroup_file
    df_pct: ($df_pct | into string)
    df_exit: ($df_exit | into string)
    systemctl_exit: ($systemctl_exit | into string)
  }
}

def make-slot-target [
  target_root: path
  slot_name: string
  timestamp: string
]: nothing -> path {
  let dir = ($target_root | path join $slot_name)
  mkdir $dir
  "payload" | save --raw ($dir | path join "blob")
  ^touch -t $timestamp $dir
  $dir
}

def make-slot-registry [
  home_root: path
  slot_name: string
]: nothing -> path {
  let slot_dir = ($home_root | path join $slot_name)
  mkdir ($slot_dir | path join "registry/cache")
  mkdir ($slot_dir | path join "registry/src")
  "crate" | save --raw ($slot_dir | path join "registry/cache/a.crate")
  "src" | save --raw ($slot_dir | path join "registry/src/a.rs")
  $slot_dir
}

def register-cgroup-proc [
  ctx: record
  cgroup_rel: string
  pid: string
  comm: string
  --cmdline: string = ""
] {
  let cg_dir = ($ctx.cgroup_root | path join ($cgroup_rel | str trim --left --char "/"))
  mkdir $cg_dir
  $"($pid)\n" | save --append --raw ($cg_dir | path join "cgroup.procs")

  let pid_dir = ($ctx.proc_dir | path join $pid)
  mkdir $pid_dir
  $"($comm)\n" | save --raw ($pid_dir | path join "comm")
  if ($cmdline | is-not-empty) {
    $cmdline | save --raw ($pid_dir | path join "cmdline")
  }
}

def run-guard [
  ctx: record
  --max-target-mb: int = 18432
  --max-disk-pct: int = 70
]: nothing -> record {
  let env_overrides = {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    STUB_DU_MAP_FILE: $ctx.du_file
    STUB_CGROUP_MAP_FILE: $ctx.cgroup_file
    STUB_DF_PCT: $ctx.df_pct
    STUB_DF_EXIT: $ctx.df_exit
    STUB_SYSTEMCTL_EXIT: $ctx.systemctl_exit
  }

  with-env $env_overrides {
    (
      run-script $SCRIPT
        --cargo-target-root $ctx.target_root
        --cargo-home-root $ctx.home_root
        --max-target-mb ($max_target_mb | into string)
        --max-disk-pct ($max_disk_pct | into string)
        --root-disk-path $ctx.root
        --cgroup-root $ctx.cgroup_root
        --proc-dir $ctx.proc_dir
    )
  }
}

def "test within-cap targets and below-threshold registries stay intact" [] {
  let ctx = (
    make-ctx
      --create-roots
      --du-map {
        "cargo-target": 12000
        "org-1": 12000
      }
      --df-pct 45
  )

  let s1 = (make-slot-target $ctx.target_root "org-1" "202601010000")
  let h1 = (make-slot-registry $ctx.home_root "org-1")

  let run = (run-guard $ctx --max-target-mb 18432 --max-disk-pct 70)

  assert equal $run.exit_code 0 $run.stderr
  assert ($s1 | path join "blob" | path exists)
  assert ($h1 | path join "registry/cache/a.crate" | path exists)
  assert ($h1 | path join "registry/src/a.rs" | path exists)
}

def "test global cap evicts oldest slots by mtime order until within cap" [] {
  let ctx = (
    make-ctx
      --create-roots
      --du-map {
        "cargo-target": 26000
        "org-1": 9000
        "org-2": 6000
        "org-3": 6000
        "org-4": 5000
      }
      --df-pct 40
  )

  # Mtime order (out of alphabetical order): org-2, org-3, org-4, org-1.
  let s1 = (make-slot-target $ctx.target_root "org-1" "202601040000")
  let s2 = (make-slot-target $ctx.target_root "org-2" "202601010000")
  let s3 = (make-slot-target $ctx.target_root "org-3" "202601020000")
  let s4 = (make-slot-target $ctx.target_root "org-4" "202601030000")

  let run = (run-guard $ctx --max-target-mb 18432)

  assert equal $run.exit_code 0 $run.stderr
  assert ($s2 | path exists)
  assert not ($s2 | path join "blob" | path exists)
  assert ($s3 | path exists)
  assert not ($s3 | path join "blob" | path exists)
  assert ($s4 | path join "blob" | path exists)
  assert ($s1 | path join "blob" | path exists)
}

def "test active slots skipped via comm and cmdline while idle listener slot is evicted" [] {
  let ctx = (
    make-ctx
      --create-roots
      --du-map {
        "cargo-target": 25000
        "org-1": 7000
        "org-2": 7000
        "org-3": 7000
        "org-4": 4000
      }
      --cgroup-map {
        "github-runner-org-1.service": "/system.slice/github-runner-org-1.service"
        "github-runner-org-2.service": "/system.slice/github-runner-org-2.service"
        "github-runner-org-3.service": "/system.slice/github-runner-org-3.service"
      }
      --df-pct 40
  )

  let s1 = (make-slot-target $ctx.target_root "org-1" "202601010000")
  let s2 = (make-slot-target $ctx.target_root "org-2" "202601020000")
  let s3 = (make-slot-target $ctx.target_root "org-3" "202601030000")
  let s4 = (make-slot-target $ctx.target_root "org-4" "202601040000")

  register-cgroup-proc $ctx "/system.slice/github-runner-org-1.service" "101" "cargo"
  (
    register-cgroup-proc
      $ctx
      "/system.slice/github-runner-org-2.service"
      "102"
      "dotnet"
      --cmdline "dotnet\u{0}/bin/Runner.Worker.dll"
  )
  register-cgroup-proc $ctx "/system.slice/github-runner-org-3.service" "103" "Runner.Listener"

  let run = (run-guard $ctx --max-target-mb 18432)

  assert equal $run.exit_code 0 $run.stderr
  assert ($s1 | path join "blob" | path exists)
  assert ($s2 | path join "blob" | path exists)
  assert ($s3 | path exists)
  assert not ($s3 | path join "blob" | path exists)
  assert ($s4 | path join "blob" | path exists)
}

def "test high root disk prunes inactive registries, skips active slots, and blocks symlinks" [] {
  let ctx = (
    make-ctx
      --create-roots
      --du-map {
        "cargo-target": 1000
        cache: 100
        src: 200
      }
      --cgroup-map {
        "github-runner-org-1.service": "/system.slice/github-runner-org-1.service"
      }
      --df-pct 75
  )

  let active_home = (make-slot-registry $ctx.home_root "org-1")
  let idle_home = (make-slot-registry $ctx.home_root "org-2")
  register-cgroup-proc $ctx "/system.slice/github-runner-org-1.service" "201" "rustc"

  # Point org-3/registry at an outside directory containing a real cache dir.
  let outside_reg = ($ctx.root | path join "outside-reg")
  mkdir ($outside_reg | path join "cache")
  "keep" | save --raw ($outside_reg | path join "cache/keep.txt")
  let escape_slot = ($ctx.home_root | path join "org-3")
  mkdir $escape_slot
  ^ln -s $outside_reg ($escape_slot | path join "registry")

  let run = (run-guard $ctx --max-disk-pct 70)

  assert equal $run.exit_code 0 $run.stderr
  assert str contains $run.stdout "refusing to clear"
  assert ($active_home | path join "registry/cache/a.crate" | path exists)
  assert ($active_home | path join "registry/src/a.rs" | path exists)
  assert ($idle_home | path join "registry/cache" | path exists)
  assert not ($idle_home | path join "registry/cache/a.crate" | path exists)
  assert ($idle_home | path join "registry/src" | path exists)
  assert not ($idle_home | path join "registry/src/a.rs" | path exists)
  assert ($outside_reg | path join "cache/keep.txt" | path exists)
}

def "test tool failures degrade safely and systemctl failure fails closed" [] {
  let du_ctx = (make-ctx --create-roots --du-map { "cargo-target": "fail" } --df-exit 1)
  let s1 = (make-slot-target $du_ctx.target_root "org-1" "202601010000")
  let h1 = (make-slot-registry $du_ctx.home_root "org-1")

  let du_run = (run-guard $du_ctx --max-target-mb 1000 --max-disk-pct 10)
  assert equal $du_run.exit_code 0 $du_run.stderr
  assert str contains $du_run.stdout "Warning: failed to measure size"
  assert str contains $du_run.stdout "Warning: failed to measure filesystem usage"
  assert ($s1 | path join "blob" | path exists)
  assert ($h1 | path join "registry/cache/a.crate" | path exists)

  let sys_ctx = (
    make-ctx
      --create-roots
      --du-map {
        "cargo-target": 25000
        "org-1": 25000
      }
      --df-pct 90
      --systemctl-exit 1
  )
  let s2 = (make-slot-target $sys_ctx.target_root "org-1" "202601010000")
  let h2 = (make-slot-registry $sys_ctx.home_root "org-1")

  let sys_run = (run-guard $sys_ctx --max-target-mb 1000 --max-disk-pct 70)
  assert equal $sys_run.exit_code 0 $sys_run.stderr
  assert str contains $sys_run.stdout "assuming active"
  assert ($s2 | path join "blob" | path exists)
  assert ($h2 | path join "registry/cache/a.crate" | path exists)
}

def "test missing target and home roots succeed cleanly" [] {
  let ctx = (make-ctx)
  let run = (run-guard $ctx)

  assert equal $run.exit_code 0 $run.stderr
}
