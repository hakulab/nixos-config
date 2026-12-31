#!/usr/bin/env nu

# ==================================================================================================
# Idle Auto-Shutdown Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "idle-shutdown.nu")

def make-env [
  ps_lines: list<string> = []
  sessions: list<record<id: string, class: string, state: string>> = []
  --uptime: string = "1200.50 4800.00"
  --ps-exit: int = 0
  --loginctl-exit: int = 0
]: nothing -> record {
  let root = (mktemp -d | path expand --strict)
  let state_file = ($root | path join "state/since")
  let uptime_file = ($root | path join "uptime")
  let log = ($root | path join "stub.log")
  let sessions_file = ($root | path join "sessions.json")
  let ps_file = ($root | path join "ps.txt")

  $uptime | save --raw $uptime_file
  "" | save --raw $log
  ($ps_lines | str join "\n") | save --raw $ps_file
  ($sessions | to json) | save --raw $sessions_file

  {
    state_file: $state_file
    uptime_file: $uptime_file
    log: $log
    ps_file: $ps_file
    sessions_file: $sessions_file
    ps_exit: ($ps_exit | into string)
    loginctl_exit: ($loginctl_exit | into string)
  }
}

def run-check [
  ctx: record
  --now: int = 10000
  --min-uptime: int = 900
  --idle: int = 1800
]: nothing -> record {
  let env_overrides = {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    STUB_LOG: $ctx.log
    STUB_PS_FILE: $ctx.ps_file
    STUB_SESSIONS_FILE: $ctx.sessions_file
    STUB_PS_EXIT: $ctx.ps_exit
    STUB_LOGINCTL_EXIT: $ctx.loginctl_exit
  }

  let run = (
    with-env $env_overrides {
      (
        run-script $SCRIPT
          --min-uptime-seconds ($min_uptime | into string)
          --idle-seconds ($idle | into string)
          --state-file $ctx.state_file
          --uptime-file $ctx.uptime_file
          --now ($now | into string)
      )
    }
  )

  let state_value = if ($ctx.state_file | path exists) {
    open --raw $ctx.state_file | str trim
  } else {
    null
  }

  {
    run: $run
    systemctl_calls: (open --raw $ctx.log | from json --objects)
    state_exists: ($ctx.state_file | path exists)
    state_value: $state_value
  }
}

def "test uptime guard clears state and skips shutdown" [] {
  let ctx = (make-env --uptime "300.00 900.00")
  mkdir ($ctx.state_file | path dirname)
  "5000\n" | save --force --raw $ctx.state_file

  let res = (run-check $ctx --now 10000 --min-uptime 900)
  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.state_exists false
  assert equal $res.systemctl_calls []
}

def "test idle start accumulation and poweroff" [] {
  let ctx = (make-env)

  let first = (run-check $ctx --now 10000 --idle 1800)
  assert equal $first.run.exit_code 0 $first.run.stderr
  assert equal $first.state_value "10000"
  assert equal $first.systemctl_calls []

  let mid = (run-check $ctx --now 11799 --idle 1800)
  assert equal $mid.run.exit_code 0 $mid.run.stderr
  assert equal $mid.state_value "10000"
  assert equal $mid.systemctl_calls []

  let trigger = (run-check $ctx --now 11800 --idle 1800)
  assert equal $trigger.run.exit_code 0 $trigger.run.stderr
  assert equal $trigger.systemctl_calls [
    {
      command: "systemctl"
      args: ["poweroff"]
    }
  ]
}

def "test corrupt state file resets idle timestamp" [] {
  let ctx = (make-env)
  mkdir ($ctx.state_file | path dirname)
  "not-a-timestamp\n" | save --force --raw $ctx.state_file

  let res = (run-check $ctx --now 10000 --idle 1800)
  assert equal $res.run.exit_code 0 $res.run.stderr
  assert equal $res.state_value "10000"
  assert equal $res.systemctl_calls []
}

def "test runner worker is busy while listener is idle" [] {
  let listener_ctx = (
    make-env ["  200 1 Runner.Listener /nix/store/runner/bin/Runner.Listener run"]
  )
  let listener = (run-check $listener_ctx --now 10000)
  assert equal $listener.run.exit_code 0 $listener.run.stderr
  assert equal $listener.state_value "10000"

  let worker_ctx = (
    make-env [
      "  200 1 Runner.Listener /nix/store/runner/bin/Runner.Listener run"
      "  201 200 Runner.Worker /nix/store/runner/bin/Runner.Worker spawnclient 1 2"
    ]
  )
  mkdir ($worker_ctx.state_file | path dirname)
  "8000\n" | save --force --raw $worker_ctx.state_file

  let worker = (run-check $worker_ctx --now 10000)
  assert equal $worker.run.exit_code 0 $worker.run.stderr
  assert equal $worker.state_exists false
  assert equal $worker.systemctl_calls []
}

def "test authenticated sshd is busy while listener and pre-auth are idle" [] {
  let idle_ctx = (
    make-env [
      "  100 1 sshd sshd: /nix/store/openssh/bin/sshd -D"
      "  101 100 sshd sshd: [accepted]"
      "  102 100 sshd-session sshd-session: [net]"
      "  103 100 sshd sshd: hakula [priv]"
    ]
  )
  let idle = (run-check $idle_ctx --now 10000)
  assert equal $idle.run.exit_code 0 $idle.run.stderr
  assert equal $idle.state_value "10000"

  for ssh_line in [
    "  104 100 sshd-session sshd-session: hakula@pts/0"
    "  105 100 sshd sshd: hakula@notty"
  ] {
    let busy_ctx = (make-env [$ssh_line])
    let busy = (run-check $busy_ctx --now 10000)
    assert equal $busy.run.exit_code 0 $busy.run.stderr
    assert equal $busy.state_exists false
    assert equal $busy.systemctl_calls []
  }
}

def "test active user logind session is busy while manager and closing are idle" [] {
  let manager_ctx = (
    make-env [] [
      {
        id: "c1"
        class: "manager"
        state: "active"
      }
    ]
  )
  let manager = (run-check $manager_ctx --now 10000)
  assert equal $manager.run.exit_code 0 $manager.run.stderr
  assert equal $manager.state_value "10000"

  let closing_ctx = (
    make-env [] [
      {
        id: "c2"
        class: "user"
        state: "closing"
      }
    ]
  )
  let closing = (run-check $closing_ctx --now 10000)
  assert equal $closing.run.exit_code 0 $closing.run.stderr
  assert equal $closing.state_value "10000"

  let user_ctx = (
    make-env [] [
      {
        id: "c3"
        class: "user"
        state: "active"
      }
    ]
  )
  let user = (run-check $user_ctx --now 10000)
  assert equal $user.run.exit_code 0 $user.run.stderr
  assert equal $user.state_exists false
  assert equal $user.systemctl_calls []
}

def "test nix-daemon child is busy while lone daemon is idle" [] {
  let lone_ctx = (make-env ["  300 1 nix-daemon nix-daemon --daemon"])
  let lone = (run-check $lone_ctx --now 10000)
  assert equal $lone.run.exit_code 0 $lone.run.stderr
  assert equal $lone.state_value "10000"

  let nix_child_ctx = (
    make-env [
      "  300 1 nix /nix/store/nix/bin/nix --daemon"
      "  301 300 nix-daemon /nix/store/nix/bin/nix-daemon 301"
    ]
  )
  let nix_child = (run-check $nix_child_ctx --now 10000)
  assert equal $nix_child.run.exit_code 0 $nix_child.run.stderr
  assert equal $nix_child.state_exists false
  assert equal $nix_child.systemctl_calls []

  let daemon_child_ctx = (
    make-env [
      "  300 1 nix-daemon /nix/store/nix/bin/nix-daemon --daemon"
      "  302 300 nix-daemon /nix/store/nix/bin/nix-daemon 302"
    ]
  )
  let daemon_child = (run-check $daemon_child_ctx --now 10000)
  assert equal $daemon_child.run.exit_code 0 $daemon_child.run.stderr
  assert equal $daemon_child.state_exists false
  assert equal $daemon_child.systemctl_calls []
}

def "test cargo and rustc are busy" [] {
  for proc_line in [
    "  400 1 cargo cargo test --workspace"
    "  401 400 rustc rustc --crate-name demo"
  ] {
    let ctx = (make-env [$proc_line])
    let res = (run-check $ctx --now 10000)
    assert equal $res.run.exit_code 0 $res.run.stderr
    assert equal $res.state_exists false
    assert equal $res.systemctl_calls []
  }
}

def "test ps failure aborts without powering off" [] {
  let ctx = (make-env --ps-exit 1)
  mkdir ($ctx.state_file | path dirname)
  "1000\n" | save --force --raw $ctx.state_file

  let res = (run-check $ctx --now 10000 --idle 1800)
  assert ($res.run.exit_code != 0)
  assert ($res.run.stderr | str contains "Failed to inspect processes")
  assert equal $res.systemctl_calls []
}

def "test loginctl list failure aborts without powering off" [] {
  let ctx = (make-env --loginctl-exit 1)
  mkdir ($ctx.state_file | path dirname)
  "1000\n" | save --force --raw $ctx.state_file

  let res = (run-check $ctx --now 10000 --idle 1800)
  assert ($res.run.exit_code != 0)
  assert ($res.run.stderr | str contains "Failed to list logind sessions")
  assert equal $res.systemctl_calls []
}
