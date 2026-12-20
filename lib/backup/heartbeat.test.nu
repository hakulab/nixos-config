#!/usr/bin/env nu

# ==================================================================================================
# Backup Heartbeat Reporter Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "heartbeat.nu")
const HEARTBEAT_URL = "https://uptime.betterstack.com/api/v1/heartbeat/test-token"

def run-heartbeat [
  --failed
  --curl-status: int = 0
  --journal-stdout: string = ""
  --journal-stderr: string = ""
]: nothing -> record {
  let dir = (mktemp -d)
  let tmp_dir = ($dir | path join "tmp")
  let url_file = ($dir | path join "heartbeat-url")
  let stub_log = ($dir | path join "stub.jsonl")

  mkdir $tmp_dir
  $"($HEARTBEAT_URL)\n" | save $url_file

  let extra_args = if $failed { ["--failed"] } else { [] }
  let run = with-env {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    TMPDIR: $tmp_dir
    STUB_LOG: $stub_log
    STUB_CURL_STATUS: ($curl_status | into string)
    STUB_JOURNAL_STDOUT: $journal_stdout
    STUB_JOURNAL_STDERR: $journal_stderr
    MONITOR_INVOCATION_ID: "inv-1234"
  } {
    run-script $SCRIPT --url-file $url_file ...$extra_args
  }

  let calls = if ($stub_log | path exists) {
    open --raw $stub_log | from json --objects
  } else {
    []
  }
  let leftover = (ls -a $tmp_dir | get name | path basename)

  {
    run: $run
    calls: $calls
    leftover: $leftover
  }
}

def "test success heartbeat posts to base URL and cleans up config" [] {
  let result = (run-heartbeat)
  let context = $"success: ($result.run.stderr)"

  assert equal $result.run.exit_code 0 $context
  assert equal $result.leftover [] $"($context): temp config file left behind"
  assert equal ($result.calls | length) 1 $context

  let call = ($result.calls | get 0)
  assert equal $call.config $'url = "($HEARTBEAT_URL)"(char nl)' $context
  assert equal $call.body "" $context
  assert ("--output" in $call.args) $context
  assert ("/dev/null" in $call.args) $context
  assert not ("--data-binary" in $call.args) $context
}

def "test failed heartbeat posts journal output to fail URL and cleans up config" [] {
  let result = (run-heartbeat --failed --journal-stdout "backup line\n" --journal-stderr "err\n")
  let context = $"failed: ($result.run.stderr)"

  assert equal $result.run.exit_code 0 $context
  assert equal $result.leftover [] $"($context): temp config file left behind"
  assert equal ($result.calls | length) 1 $context

  let call = ($result.calls | get 0)
  assert equal $call.config $'url = "($HEARTBEAT_URL)/fail"(char nl)' $context
  assert equal $call.body "backup line\nerr\n" $context
  assert ("--output" in $call.args) $context
  assert ("/dev/null" in $call.args) $context
  assert ("--data-binary" in $call.args) $context
}

def "test curl failure propagates non-zero exit code and cleans up config" [] {
  let success_mode = (run-heartbeat --curl-status 22)
  assert not equal $success_mode.run.exit_code 0 "success mode should fail when curl fails"
  assert equal $success_mode.leftover [] "success mode should clean up temp config on curl failure"

  let failed_mode = (run-heartbeat --failed --curl-status 22 --journal-stdout "boom\n")
  assert not equal $failed_mode.run.exit_code 0 "failed mode should fail when curl fails"
  assert equal $failed_mode.leftover [] "failed mode should clean up temp config on curl failure"
}
