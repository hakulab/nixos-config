#!/usr/bin/env nu

# ==================================================================================================
# Remote-Build Disk Guard Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "disk-guard.nu")

def make-env [du_map: record = {}]: nothing -> record {
  let root = (mktemp -d | path expand --strict)
  let target_dir = ($root | path join "target")
  let proc_dir = ($root | path join "proc")
  let log = ($root | path join "stub.log")
  let ps_file = ($root | path join "ps.txt")
  let du_file = ($root | path join "du.json")
  let fuser_file = ($root | path join "fuser.json")

  mkdir $proc_dir
  "" | save --raw $log
  "" | save --raw $ps_file
  ($du_map | to json) | save --raw $du_file
  ([] | to json) | save --raw $fuser_file

  {
    target_dir: $target_dir
    proc_dir: $proc_dir
    log: $log
    ps_file: $ps_file
    du_file: $du_file
    fuser_file: $fuser_file
  }
}

def make-repo-dir [
  target_dir: path
  name: string
  timestamp: string
  --lock-timestamp: string
] {
  let dir = ($target_dir | path join $name)
  mkdir $dir
  if $lock_timestamp != null {
    let lock_file = ($dir | path join ".cargo-lock")
    "" | save --raw $lock_file
    ^touch -t $lock_timestamp $lock_file
  }
  ^touch -t $timestamp $dir
}

def write-proc-env [
  proc_dir: path
  pid: string
  entries: list<string>
] {
  let pid_dir = ($proc_dir | path join $pid)
  mkdir $pid_dir
  ($entries | str join (char nul)) | save --raw ($pid_dir | path join "environ")
}

def run-guard [
  ctx: record
  --max-target-bytes: int = 1000
  --min-free-bytes: int = 25000000000
  --extra-env: record = {}
]: nothing -> record {
  let env_overrides = (
    {
      PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
      STUB_LOG: $ctx.log
      STUB_PS_FILE: $ctx.ps_file
      STUB_DU_MAP_FILE: $ctx.du_file
      STUB_FUSER_PATHS_FILE: $ctx.fuser_file
      STUB_DF_AVAIL: "50000000000"
    }
    | merge $extra_env
  )

  let run = (
    with-env $env_overrides {
      (
        run-script $SCRIPT
          --target-dir $ctx.target_dir
          --max-target-bytes ($max_target_bytes | into string)
          --min-free-bytes ($min_free_bytes | into string)
          --proc-dir $ctx.proc_dir
      )
    }
  )

  let remaining = if ($ctx.target_dir | path exists) {
    ls --short-names $ctx.target_dir | get name | sort
  } else {
    []
  }

  {
    run: $run
    remaining: $remaining
    systemctl_calls: (open --raw $ctx.log | from json --objects)
  }
}

def "test missing target dir succeeds" [] {
  let ctx = (make-env)
  let res = (run-guard $ctx)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining []
  assert equal $res.systemctl_calls []
}

def "test cap eviction uses cargo-lock mtime precedence" [] {
  let ctx = (
    make-env {
      repo-a: 600
      repo-b: 600
      repo-c: 400
    }
  )

  # repo-a has the oldest directory mtime, but its .cargo-lock is newer than repo-b.
  make-repo-dir $ctx.target_dir "repo-a" "202601010000" --lock-timestamp "202601030000"
  make-repo-dir $ctx.target_dir "repo-b" "202601020000"
  make-repo-dir $ctx.target_dir "repo-c" "202601040000"

  let res = (run-guard $ctx --max-target-bytes 1000)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["repo-a" "repo-c"]
  assert equal $res.systemctl_calls []
}

def "test active dir skipped via process args" [] {
  let ctx = (
    make-env {
      repo-active: 600
      repo-idle: 600
      repo-newest: 400
    }
  )

  make-repo-dir $ctx.target_dir "repo-active" "202601010000"
  make-repo-dir $ctx.target_dir "repo-idle" "202601020000"
  make-repo-dir $ctx.target_dir "repo-newest" "202601030000"

  let active_dir = ($ctx.target_dir | path join "repo-active")
  $"  101 clippy-driver clippy-driver --out-dir ($active_dir)/debug/deps\n"
  | save --force --raw $ctx.ps_file

  let res = (run-guard $ctx --max-target-bytes 1000)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["repo-active" "repo-newest"]
  assert equal $res.systemctl_calls []
}

def "test active dir skipped via env exact and subpath, not siblings" [] {
  let ctx = (
    make-env {
      repo: 500
      app: 500
      app-sub: 500
      repo-2: 500
    }
  )

  make-repo-dir $ctx.target_dir "repo" "202601010000"
  make-repo-dir $ctx.target_dir "app" "202601020000"
  make-repo-dir $ctx.target_dir "app-sub" "202601030000"
  make-repo-dir $ctx.target_dir "repo-2" "202601040000"

  [
    "  201 cargo-nextest cargo-nextest run"
    "  202 sccache sccache rustc"
  ]
  | str join "\n"
  | save --force --raw $ctx.ps_file

  let exact_dir = ($ctx.target_dir | path join "repo")
  let sub_dir = ($ctx.target_dir | path join "app-sub")
  write-proc-env $ctx.proc_dir "201" [$"CARGO_TARGET_DIR=($exact_dir)/"]
  write-proc-env $ctx.proc_dir "202" [$"CARGO_TARGET_DIR=($sub_dir)/nested"]

  let res = (run-guard $ctx --max-target-bytes 1000)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["app-sub" "repo"]
  assert equal $res.systemctl_calls []
}

def "test active dir skipped via fuser without rust processes" [] {
  let ctx = (
    make-env {
      repo-locked: 600
      repo-idle: 600
    }
  )

  make-repo-dir $ctx.target_dir "repo-locked" "202601010000" --lock-timestamp "202601010000"
  make-repo-dir $ctx.target_dir "repo-idle" "202601020000"

  [($ctx.target_dir | path join "repo-locked" ".cargo-lock")]
  | to json
  | save --force --raw $ctx.fuser_file

  let res = (run-guard $ctx --max-target-bytes 600)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["repo-locked"]
  assert equal $res.systemctl_calls []
}

def "test du failure warns and skips dir" [] {
  let ctx = (
    make-env {
      repo-mutating: "fail"
      repo-old: 700
      repo-new: 500
    }
  )

  make-repo-dir $ctx.target_dir "repo-mutating" "202601010000"
  make-repo-dir $ctx.target_dir "repo-old" "202601020000"
  make-repo-dir $ctx.target_dir "repo-new" "202601030000"

  let res = (run-guard $ctx --max-target-bytes 600)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert str contains $res.run.stderr "Warning: skipping"
  assert equal $res.remaining ["repo-mutating" "repo-new"]
  assert equal $res.systemctl_calls []
}

def "test low free space prunes inactive dirs and starts nh-clean" [] {
  let ctx = (
    make-env {
      repo-active: 400
      repo-idle: 400
    }
  )

  make-repo-dir $ctx.target_dir "repo-active" "202601010000"
  make-repo-dir $ctx.target_dir "repo-idle" "202601020000"

  let active_dir = ($ctx.target_dir | path join "repo-active")
  $"  301 rustdoc rustdoc --out-dir ($active_dir)/doc\n"
  | save --force --raw $ctx.ps_file

  let res = (
    run-guard $ctx
      --max-target-bytes 1000
      --min-free-bytes 25000000000
      --extra-env {STUB_DF_AVAIL: "10000000000"}
  )

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["repo-active"]
  assert equal $res.systemctl_calls [
    {
      command: "systemctl"
      args: ["start" "nh-clean.service"]
    }
  ]
}

def "test ps failure aborts without evicting or starting nh-clean" [] {
  let ctx = (make-env {repo-a: 1500})
  make-repo-dir $ctx.target_dir "repo-a" "202601010000"

  let res = (
    run-guard $ctx
      --max-target-bytes 1000
      --extra-env {
        STUB_PS_EXIT: "1"
        STUB_DF_AVAIL: "10000000000"
      }
  )

  assert ($res.run.exit_code != 0)
  assert str contains $res.run.stderr "Failed to inspect processes"
  assert equal $res.remaining ["repo-a"]
  assert equal $res.systemctl_calls []
}
