#!/usr/bin/env nu

# ==================================================================================================
# GitHub Actions Runner Job Hook Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "job-hook.nu")

def make-ctx [
  --du-map: record = {}
  --df-pct: int = 30
  --df-exit: int = 0
]: nothing -> record {
  let root = (mktemp -d | path expand --strict)
  let work_dir = ($root | path join "work/org-1")
  let workspace = ($work_dir | path join "repo")
  let target_dir = ($root | path join "target/org-1")
  let cargo_home = ($root | path join "home/org-1")
  let du_file = ($root | path join "du.json")

  mkdir $workspace
  mkdir $target_dir
  mkdir ($cargo_home | path join "registry/cache")
  mkdir ($cargo_home | path join "registry/src")

  ($du_map | to json) | save --raw $du_file

  {
    root: $root
    work_dir: $work_dir
    workspace: $workspace
    target_dir: $target_dir
    cargo_home: $cargo_home
    du_file: $du_file
    df_pct: ($df_pct | into string)
    df_exit: ($df_exit | into string)
  }
}

def run-hook [
  ctx: record
  phase: string = "completed"
  --work-dir: string
  --workspace: string
  --max-target-mb: int = 4096
  --max-disk-pct: int = 60
]: nothing -> record {
  let wd = if $work_dir != null { $work_dir } else { $ctx.work_dir }
  let ws = if $workspace != null { $workspace } else { $ctx.workspace }
  let env_overrides = {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    STUB_DU_MAP_FILE: $ctx.du_file
    STUB_DF_PCT: $ctx.df_pct
    STUB_DF_EXIT: $ctx.df_exit
    CARGO_HOME: $ctx.cargo_home
    CARGO_TARGET_DIR: $ctx.target_dir
    GITHUB_RUNNER_WORK_DIR: $wd
    GITHUB_WORKSPACE: $ws
  }

  with-env $env_overrides {
    (
      run-script $SCRIPT
        --phase $phase
        --max-target-mb ($max_target_mb | into string)
        --max-disk-pct ($max_disk_pct | into string)
    )
  }
}

def "test started phase preserves workspace and keeps under-cap target" [] {
  let ctx = (make-ctx --du-map {org-1: 100} --df-pct 30)
  "keep" | save --raw ($ctx.workspace | path join "file.txt")
  "artifact" | save --raw ($ctx.target_dir | path join "bin")

  let run = (run-hook $ctx "started")

  assert equal $run.exit_code 0 $run.stderr
  assert ($ctx.workspace | path join "file.txt" | path exists)
  assert ($ctx.target_dir | path join "bin" | path exists)
}

def "test completed phase clears read-only workspace dirs and preserves symlinks" [] {
  let ctx = (
    make-ctx
      --du-map {
        org-1: 100
        repo: 5
      }
      --df-pct 30
  )
  let ro_dir = ($ctx.workspace | path join "ro-dir")
  mkdir $ro_dir
  "data" | save --raw ($ro_dir | path join "artifact")
  ^chmod 0555 $ro_dir

  let state = ($ctx.root | path join "state")
  mkdir $state
  "runner" | save --raw ($state | path join ".runner")
  ^ln -s ($state | path join ".runner") ($ctx.work_dir | path join ".runner")

  let run = (run-hook $ctx "completed")

  assert equal $run.exit_code 0 $run.stderr
  assert ($ctx.workspace | path exists)
  assert not ($ro_dir | path exists)
  assert (($ctx.work_dir | path join ".runner" | path type) == "symlink")
}

def "test completed phase refuses symlink escape, sibling prefix, self, and empty work dir" [] {
  let ctx = (make-ctx --du-map {org-1: 100} --df-pct 30)
  let outside_sub = ($ctx.root | path join "outside/sub")
  mkdir $outside_sub
  "secret" | save --raw ($outside_sub | path join "keep.txt")

  let escape_link = ($ctx.work_dir | path join "escape")
  ^ln -s ($ctx.root | path join "outside") $escape_link
  let escape_leaf = ($escape_link | path join "sub")

  let escape_run = (run-hook $ctx "completed" --workspace $escape_leaf)
  assert equal $escape_run.exit_code 0 $escape_run.stderr
  assert str contains $escape_run.stdout "refusing to clear"
  assert ($outside_sub | path join "keep.txt" | path exists)

  let sibling_dir = ($ctx.root | path join "work/org-1-other")
  mkdir $sibling_dir
  "sibling" | save --raw ($sibling_dir | path join "keep.txt")

  let sibling_run = (run-hook $ctx "completed" --workspace $sibling_dir)
  assert equal $sibling_run.exit_code 0 $sibling_run.stderr
  assert str contains $sibling_run.stdout "refusing to clear"
  assert ($sibling_dir | path join "keep.txt" | path exists)

  "keep-work" | save --raw ($ctx.work_dir | path join "sentinel")
  let self_run = (run-hook $ctx "completed" --workspace $ctx.work_dir)
  assert equal $self_run.exit_code 0 $self_run.stderr
  assert str contains $self_run.stdout "refusing to clear"
  assert ($ctx.work_dir | path join "sentinel" | path exists)

  "keep-ws" | save --raw ($ctx.workspace | path join "keep.txt")
  let empty_wd_run = (run-hook $ctx "completed" --work-dir "")
  assert equal $empty_wd_run.exit_code 0 $empty_wd_run.stderr
  assert str contains $empty_wd_run.stdout "skipping workspace cleanup"
  assert ($ctx.workspace | path join "keep.txt" | path exists)
}

def "test over-cap target clears target only when disk usage is below threshold" [] {
  let ctx = (
    make-ctx
      --du-map {
        org-1: 5000
        repo: 1
      }
      --df-pct 45
  )
  "obj" | save --raw ($ctx.target_dir | path join "a.o")
  "crate" | save --raw ($ctx.cargo_home | path join "registry/cache/a.crate")
  "src" | save --raw ($ctx.cargo_home | path join "registry/src/a.rs")

  let run = (run-hook $ctx "completed" --max-target-mb 4096 --max-disk-pct 60)

  assert equal $run.exit_code 0 $run.stderr
  assert ($ctx.target_dir | path exists)
  assert not ($ctx.target_dir | path join "a.o" | path exists)
  assert ($ctx.cargo_home | path join "registry/cache/a.crate" | path exists)
  assert ($ctx.cargo_home | path join "registry/src/a.rs" | path exists)
}

def "test high disk usage clears target and both cargo registry dirs" [] {
  let ctx = (
    make-ctx
      --du-map {
        org-1: 500
        repo: 1
        cache: 10
        src: 20
      }
      --df-pct 60
  )
  "obj" | save --raw ($ctx.target_dir | path join "a.o")
  "crate" | save --raw ($ctx.cargo_home | path join "registry/cache/a.crate")
  "src" | save --raw ($ctx.cargo_home | path join "registry/src/a.rs")

  let run = (run-hook $ctx "completed" --max-target-mb 4096 --max-disk-pct 60)

  assert equal $run.exit_code 0 $run.stderr
  assert ($ctx.target_dir | path exists)
  assert not ($ctx.target_dir | path join "a.o" | path exists)
  assert ($ctx.cargo_home | path join "registry/cache" | path exists)
  assert not ($ctx.cargo_home | path join "registry/cache/a.crate" | path exists)
  assert ($ctx.cargo_home | path join "registry/src" | path exists)
  assert not ($ctx.cargo_home | path join "registry/src/a.rs" | path exists)
}

def "test du and df failures warn and keep caches without aborting" [] {
  let du_ctx = (make-ctx --du-map {org-1: "fail"} --df-pct 90)
  "obj" | save --raw ($du_ctx.target_dir | path join "a.o")

  let du_run = (run-hook $du_ctx "started")
  assert equal $du_run.exit_code 0 $du_run.stderr
  assert str contains $du_run.stdout "Warning: failed to measure size"
  assert ($du_ctx.target_dir | path join "a.o" | path exists)

  let df_ctx = (make-ctx --du-map {org-1: 5000} --df-exit 1)
  "obj" | save --raw ($df_ctx.target_dir | path join "a.o")

  let df_run = (run-hook $df_ctx "started")
  assert equal $df_run.exit_code 0 $df_run.stderr
  assert str contains $df_run.stdout "Warning: failed to measure filesystem usage"
  assert ($df_ctx.target_dir | path join "a.o" | path exists)
}
