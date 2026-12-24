#!/usr/bin/env nu

# ==================================================================================================
# HTTP Liveness Heartbeat Reporter Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "http.nu")
const HEALTH_URL = "http://127.0.0.1:8080/health"
const HEARTBEAT_URL = "https://uptime.betterstack.com/api/v1/heartbeat/test-token"

def run-http-heartbeat [
  --url-content: string = $"($HEARTBEAT_URL)\n"
  --missing-url-file
  --health-status: int = 0
  --ping-status: int = 0
]: nothing -> record {
  let dir = (mktemp -d)
  let url_file = ($dir | path join "heartbeat-url")
  let stub_log = ($dir | path join "stub.jsonl")

  if not $missing_url_file {
    $url_content | save $url_file
  }

  let run = with-env {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    STUB_LOG: $stub_log
    STUB_HEALTH_STATUS: ($health_status | into string)
    STUB_PING_STATUS: ($ping_status | into string)
  } {
    run-script $SCRIPT --health-url $HEALTH_URL --url-file $url_file
  }

  let calls = if ($stub_log | path exists) {
    open --raw $stub_log | from json --objects
  } else {
    []
  }

  {
    run: $run
    calls: $calls
  }
}

def "test success probes health endpoint and pings heartbeat via stdin" [] {
  let result = (run-http-heartbeat)
  let context = $"success: ($result.run.stderr)"

  assert equal $result.run.exit_code 0 $context
  assert equal $result.calls [
    {
      args: [
        $HEALTH_URL
        "-fsSL"
        "--connect-timeout"
        "5"
        "--max-time"
        "10"
        "--output"
        "/dev/null"
      ]
      config: ""
    }
    {
      args: [
        "-fsSL"
        "--connect-timeout"
        "5"
        "--max-time"
        "15"
        "--output"
        "/dev/null"
        "--config"
        "-"
      ]
      config: $'url = "($HEARTBEAT_URL)"(char nl)'
    }
  ] $context
}

def "test health probe failure skips heartbeat ping" [] {
  let result = (run-http-heartbeat --health-status 22)
  let context = $"health failure: ($result.run.stderr)"

  assert equal $result.run.exit_code 22 $context
  assert equal ($result.calls | length) 1 $context
}

def "test heartbeat ping failure propagates non-zero exit code" [] {
  let result = (run-http-heartbeat --ping-status 22)
  let context = $"ping failure: ($result.run.stderr)"

  assert equal $result.run.exit_code 22 $context
  assert equal ($result.calls | length) 2 $context
}

def "test empty or missing URL file fails before probing" [] {
  let empty = (run-http-heartbeat --url-content "   \n\t\n")
  assert not equal $empty.run.exit_code 0 "whitespace-only URL file should fail"
  assert equal ($empty.calls | length) 0 "whitespace-only URL file should not call curl"

  let missing = (run-http-heartbeat --missing-url-file)
  assert not equal $missing.run.exit_code 0 "missing URL file should fail"
  assert equal ($missing.calls | length) 0 "missing URL file should not call curl"
}
