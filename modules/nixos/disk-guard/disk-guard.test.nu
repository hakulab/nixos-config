#!/usr/bin/env nu

# ==================================================================================================
# Remote-Build Disk Guard Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "disk-guard.nu")

def make-env [
  --ps-lines: list<string> = []
  --du-map: record = {}
  --fuser-paths: list<string> = []
  --df-avail: int = 50000000000
  --ps-exit: int = 0
  --df-exit: int = 0
  --systemctl-exit: int = 0
  --create-target-dir
]: nothing -> record {
  let root = (mktemp -d | path expand --strict)
  let target_dir = ($root | path join "target")
  let proc_dir = ($root | path join "proc")
  let log = ($root | path join "stub.log")
  let ps_file = ($root | path join "ps.txt")
  let du_file = ($root | path join "du.json")
  let fuser_file = ($root | path join "fuser.json")

  if $create_target_dir {
    mkdir $target_dir
  }
  mkdir $proc_dir

  "" | save --raw $log
  ($ps_lines | str join "\n") | save --raw $ps_file
  ($du_map | to json) | save --raw $du_file
  ($fuser_paths | to json) | save --raw $fuser_file

  {
    root: $root
    target_dir: $target_dir
    proc_dir: $proc_dir
    log: $log
    ps_file: $ps_file
    du_file: $du_file
    fuser_file: $fuser_file
    df_avail: ($df_avail | into string)
    ps_exit: ($ps_exit | into string)
    df_exit: ($df_exit | into string)
    systemctl_exit: ($systemctl_exit | into string)
  }
}

def make-repo-dir [
  target_dir: path
  name: string
  timestamp: string
  --lock-timestamp: string
]: nothing -> path {
  let dir = ($target_dir | path join $name)
  mkdir $dir
  if $lock_timestamp != null {
    let lock_file = ($dir | path join ".cargo-lock")
    "" | save --raw $lock_file
    ^touch -t $lock_timestamp $lock_file
  }
  ^touch -t $timestamp $dir
  $dir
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
]: nothing -> record {
  let env_overrides = {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    STUB_LOG: $ctx.log
    STUB_PS_FILE: $ctx.ps_file
    STUB_DU_MAP_FILE: $ctx.du_file
    STUB_FUSER_PATHS_FILE: $ctx.fuser_file
    STUB_DF_AVAIL: $ctx.df_avail
    STUB_PS_EXIT: $ctx.ps_exit
    STUB_DF_EXIT: $ctx.df_exit
    STUB_SYSTEMCTL_EXIT: $ctx.systemctl_exit
  }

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

def "test missing target dir succeeds without error" [] {
  let ctx = (make-env)
  let res = (run-guard $ctx)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining []
  assert equal $res.systemctl_calls []
}

def "test oldest-first cap eviction respects cargo-lock mtime precedence" [] {
  let ctx = (
    make-env --create-target-dir --du-map {
      repo-a: 600
      repo-b: 600
      repo-c: 400
    }
  )

  # repo-a has the oldest directory mtime, but its .cargo-lock is newer than repo-b.
  make-repo-dir $ctx.target_dir "repo-a" "202601010000" --lock-timestamp "202601030000" | ignore
  make-repo-dir $ctx.target_dir "repo-b" "202601020000" | ignore
  make-repo-dir $ctx.target_dir "repo-c" "202601040000" | ignore

  let res = (run-guard $ctx --max-target-bytes 1000)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["repo-a" "repo-c"]
  assert equal $res.systemctl_calls []
}

def "test active dir skipped via process args" [] {
  let ctx = (
    make-env --create-target-dir --du-map {
      repo-active: 600
      repo-idle: 600
      repo-newest: 400
    }
  )

  let active_dir = (make-repo-dir $ctx.target_dir "repo-active" "202601010000")
  make-repo-dir $ctx.target_dir "repo-idle" "202601020000" | ignore
  make-repo-dir $ctx.target_dir "repo-newest" "202601030000" | ignore

  $"  101 clippy-driver clippy-driver --out-dir ($active_dir)/debug/deps\n"
  | save --force --raw $ctx.ps_file

  let res = (run-guard $ctx --max-target-bytes 1000)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["repo-active" "repo-newest"]
  assert equal $res.systemctl_calls []
}

def "test active dir skipped via cargo target dir env exact, subpath, and not sibling" [] {
  let ctx = (
    make-env --create-target-dir --du-map {
      repo: 500
      app: 500
      app-sub: 500
      repo-2: 500
    }
  )

  let exact_dir = (make-repo-dir $ctx.target_dir "repo" "202601010000")
  make-repo-dir $ctx.target_dir "app" "202601020000" | ignore
  let sub_dir = (make-repo-dir $ctx.target_dir "app-sub" "202601030000")
  make-repo-dir $ctx.target_dir "repo-2" "202601040000" | ignore

  [
    "  201 cargo-nextest cargo-nextest run"
    "  202 sccache sccache rustc"
  ]
  | str join "\n"
  | save --force --raw $ctx.ps_file

  write-proc-env $ctx.proc_dir "201" [$"CARGO_TARGET_DIR=($exact_dir)/"]
  write-proc-env $ctx.proc_dir "202" [$"CARGO_TARGET_DIR=($sub_dir)/nested"]

  let res = (run-guard $ctx --max-target-bytes 1000)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["app-sub" "repo"]
  assert equal $res.systemctl_calls []
}

def "test active dir skipped via fuser even with no rust processes" [] {
  let ctx = (
    make-env --create-target-dir --du-map {
      repo-locked: 600
      repo-idle: 600
    }
  )

  let locked_dir = (
    make-repo-dir $ctx.target_dir "repo-locked" "202601010000" --lock-timestamp "202601010000"
  )
  make-repo-dir $ctx.target_dir "repo-idle" "202601020000" | ignore

  [($locked_dir | path join ".cargo-lock")]
  | to json
  | save --force --raw $ctx.fuser_file

  let res = (run-guard $ctx --max-target-bytes 600)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.remaining ["repo-locked"]
  assert equal $res.systemctl_calls []
}

def "test du transient failure warns and skips dir without aborting" [] {
  let ctx = (
    make-env --create-target-dir --du-map {
      repo-mutating: "fail"
      repo-old: 700
      repo-new: 500
    }
  )

  make-repo-dir $ctx.target_dir "repo-mutating" "202601010000" | ignore
  make-repo-dir $ctx.target_dir "repo-old" "202601020000" | ignore
  make-repo-dir $ctx.target_dir "repo-new" "202601030000" | ignore

  let res = (run-guard $ctx --max-target-bytes 600)

  assert equal $res.run.exit_code 0 $res.run.stderr
  assert ($res.run.stderr | str contains "Warning: skipping")
  assert equal $res.remaining ["repo-mutating" "repo-new"]
  assert equal $res.systemctl_calls []
}

def "test low free space prunes remaining inactive dirs and starts nh-clean" [] {
  let ctx = (
    make-env
      --create-target-dir
      --df-avail 10000000000
      --du-map {
        repo-active: 400
        repo-idle: 400
      }
  )

  let active_dir = (make-repo-dir $ctx.target_dir "repo-active" "202601010000")
  make-repo-dir $ctx.target_dir "repo-idle" "202601020000" | ignore

  $"  301 rustdoc rustdoc --out-dir ($active_dir)/doc\n"
  | save --force --raw $ctx.ps_file

  let res = (run-guard $ctx --max-target-bytes 1000 --min-free-bytes 25000000000)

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
  let ctx = (
    make-env
      --create-target-dir
      --ps-exit 1
      --df-avail 10000000000
      --du-map {
        repo-a: 1500
      }
  )
  make-repo-dir $ctx.target_dir "repo-a" "202601010000" | ignore

  let res = (run-guard $ctx --max-target-bytes 1000)

  assert ($res.run.exit_code != 0)
  assert ($res.run.stderr | str contains "Failed to inspect processes")
  assert equal $res.remaining ["repo-a"]
  assert equal $res.systemctl_calls []
}

def "test df failure aborts without starting nh-clean" [] {
  let ctx = (make-env --df-exit 1)

  let res = (run-guard $ctx)

  assert ($res.run.exit_code != 0)
  assert ($res.run.stderr | str contains "Failed to check free space")
  assert equal $res.systemctl_calls []
}

def "test systemctl failure aborts with error" [] {
  let ctx = (make-env --df-avail 10000000000 --systemctl-exit 1)

  let res = (run-guard $ctx --min-free-bytes 25000000000)

  assert ($res.run.exit_code != 0)
  assert ($res.run.stderr | str contains "Failed to start nh-clean.service")
  assert equal $res.systemctl_calls [
    {
      command: "systemctl"
      args: ["start" "nh-clean.service"]
    }
  ]
}
