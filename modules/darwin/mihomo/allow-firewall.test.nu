#!/usr/bin/env nu

# ==================================================================================================
# Mihomo Firewall Whitelist Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "allow-firewall.nu")
const ACTIVE_BIN = "/nix/store/ccc00000000000000000000000000000-mihomo-1.19.34/bin/mihomo"
const STALE_BIN_A = "/nix/store/aaa00000000000000000000000000000-mihomo-1.19.0/bin/mihomo"
const STALE_BIN_B = "/nix/store/bbb00000000000000000000000000000-mihomo-1.19.1/bin/mihomo"

def stub-path [] {
  $env.NU_TEST_STUBS | path join "socketfilterfw"
}

def "test allow adds and unblocks active mihomo binary" [] {
  let dir = (mktemp --directory)
  let log = ($dir | path join "calls.jsonl")
  touch $log

  let run = with-env {
    SOCKETFILTERFW: (stub-path)
    STUB_LOG: $log
  } {
    (
      run-script $SCRIPT
        --mihomo-bin $ACTIVE_BIN
        allow
    )
  }

  assert equal $run.exit_code 0 $run.stderr
  assert equal $run.stderr ""
  assert equal (open $log | from json --objects) [
    {args: [--add $ACTIVE_BIN]}
    {args: [--unblockapp $ACTIVE_BIN]}
  ]
}

def "test prune removes stale mihomo entries and preserves active and unrelated apps" [] {
  let dir = (mktemp --directory)
  let log = ($dir | path join "calls.jsonl")
  touch $log

  let listapps = (
    [
      "Total number of apps = 5 "
      $"1 : ($STALE_BIN_A) "
      "             (Allow incoming connections)"
      $"  2 : ($STALE_BIN_B) \(Allow incoming connections\)"
      $"3 : ($ACTIVE_BIN) "
      "             (Allow incoming connections)"
      "4 : /Applications/Clash Verge.app/Contents/MacOS/verge-mihomo-alpha "
      "             (Allow incoming connections)"
      "5 : /nix/store/ddd00000000000000000000000000000-tailscale-1.98.10/bin/.tailscaled-wrapped "
      "             (Allow incoming connections)"
    ]
    | str join "\n"
  )

  let run = with-env {
    SOCKETFILTERFW: (stub-path)
    STUB_LOG: $log
    STUB_LISTAPPS_STDOUT: $"($listapps)\n"
  } {
    (
      run-script $SCRIPT
        --mihomo-bin $ACTIVE_BIN
        prune
    )
  }

  assert equal $run.exit_code 0 $run.stderr
  assert equal $run.stderr ""
  assert equal (open $log | from json --objects) [
    {args: [--listapps]}
    {args: [--remove $STALE_BIN_A]}
    {args: [--remove $STALE_BIN_B]}
  ]
}

def "test prune handles empty listapps output" [] {
  let dir = (mktemp --directory)
  let log = ($dir | path join "calls.jsonl")
  touch $log

  let run = with-env {
    SOCKETFILTERFW: (stub-path)
    STUB_LOG: $log
    STUB_LISTAPPS_STDOUT: "Total number of apps = 0 \n"
  } {
    (
      run-script $SCRIPT
        --mihomo-bin $ACTIVE_BIN
        prune
    )
  }

  assert equal $run.exit_code 0 $run.stderr
  assert equal $run.stderr ""
  assert equal (open $log | from json --objects) [
    {args: [--listapps]}
  ]
}

def "test non-zero socketfilterfw exits log warnings with stderr and stdout" [] {
  let dir = (mktemp --directory)
  let prune_log = ($dir | path join "prune.jsonl")
  let allow_log = ($dir | path join "allow.jsonl")
  touch $prune_log
  touch $allow_log

  let prune_run = with-env {
    SOCKETFILTERFW: (stub-path)
    STUB_LOG: $prune_log
    STUB_LISTAPPS_STATUS: "1"
    STUB_LISTAPPS_STDOUT: "firewall busy\n"
    STUB_LISTAPPS_STDERR: "permission denied\n"
  } {
    (
      run-script $SCRIPT
        --mihomo-bin $ACTIVE_BIN
        prune
    )
  }

  assert equal $prune_run.exit_code 0
  assert equal ($prune_run.stderr | str trim) "warning: socketfilterfw --listapps failed: permission denied; firewall busy"
  assert equal (open $prune_log | from json --objects) [
    {args: [--listapps]}
  ]

  let allow_run = with-env {
    SOCKETFILTERFW: (stub-path)
    STUB_LOG: $allow_log
    STUB_FAIL_FLAG: "--add"
    STUB_FAIL_STATUS: "1"
    STUB_FAIL_STDOUT: "could not add app\n"
    STUB_FAIL_STDERR: "operation not permitted\n"
  } {
    (
      run-script $SCRIPT
        --mihomo-bin $ACTIVE_BIN
        allow
    )
  }

  assert equal $allow_run.exit_code 0
  assert equal ($allow_run.stderr | str trim) $"warning: socketfilterfw --add ($ACTIVE_BIN) failed: operation not permitted; could not add app"
  assert equal (open $allow_log | from json --objects) [
    {args: [--add $ACTIVE_BIN]}
    {args: [--unblockapp $ACTIVE_BIN]}
  ]
}

def "test missing socketfilterfw exits cleanly" [] {
  let dir = (mktemp --directory)

  let run = with-env {
    SOCKETFILTERFW: ($dir | path join "missing-socketfilterfw")
  } {
    (
      run-script $SCRIPT
        --mihomo-bin $ACTIVE_BIN
        allow
    )
  }

  assert equal $run.exit_code 0 $run.stderr
  assert equal $run.stderr ""
}
