#!/usr/bin/env nu

# ==================================================================================================
# Darwin Restic Backup Runner Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "run.nu")

def setup-fixture [
  --config-overrides: record = {}
  --env-lines: list<string>
]: nothing -> record {
  let dir = (mktemp -d)
  let log = ($dir | path join "calls.jsonl")
  let password_file = ($dir | path join "password")
  let cache_dir = ($dir | path join "cache")
  let repository = "rclone:remote:backups/docs"
  touch $log
  "dummy-password\n" | save $password_file

  let env_file = if $env_lines != null {
    let path = ($dir | path join "backend.env")
    ($env_lines | str join "\n") + "\n" | save $path
    $path
  } else {
    null
  }

  let config_path = ($dir | path join "config.json")
  {
    name: "docs"
    repository: $repository
    paths: ["/home/u/docs"]
    passwordFile: $password_file
    environmentFile: $env_file
    pruneOpts: ["--keep-daily" "7"]
    cacheDir: $cache_dir
    extraBackupArgs: ["--tag" "docs"]
    heartbeat: null
  }
  | merge $config_overrides
  | to json
  | save $config_path

  {
    config: $config_path
    log: $log
    repository: $repository
    password_file: $password_file
    cache_dir: $cache_dir
  }
}

def invoke [
  fixture: record
  --probe-exit: int = 0
  --probe-stderr: string = ""
  --env-keys: list<string> = []
]: nothing -> record {
  let run = with-env {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    STUB_LOG: $fixture.log
    STUB_PROBE_EXIT: ($probe_exit | into string)
    STUB_PROBE_STDERR: $probe_stderr
    STUB_ENV_KEYS: ($env_keys | to json --raw)
  } {
    run-script $SCRIPT --config $fixture.config
  }

  {
    run: $run
    calls: (open --raw $fixture.log | from json --objects)
  }
}

def "test commonArgs prepended to cat config, init, backup, and forget" [] {
  let common = ["--retry-lock" "5m" "-o" "rclone.timeout=5m"]
  let fx = (setup-fixture --config-overrides {commonArgs: $common})

  let result = (invoke $fx --probe-exit 10)
  assert equal $result.run.exit_code 0 $result.run.stderr

  assert equal ($result.calls | get args) [
    ($common ++ ["cat" "config"])
    ($common ++ ["init"])
    ($common ++ ["backup" "--tag" "docs" "--" "/home/u/docs"])
    ($common ++ ["forget" "--prune" "--keep-daily" "7"])
  ]
}

def "test omitted and empty commonArgs and defaultEnv succeed without error" [] {
  let cases = [
    {
      name: "omitted"
      overrides: {}
    }
    {
      name: "empty"
      overrides: {
        commonArgs: []
        defaultEnv: {}
      }
    }
  ]

  let env_keys = [
    "RESTIC_REPOSITORY"
    "RESTIC_PASSWORD_FILE"
    "RESTIC_CACHE_DIR"
  ]

  for case in $cases {
    let fx = (setup-fixture --config-overrides $case.overrides)

    let result = (invoke $fx --env-keys $env_keys)
    assert equal $result.run.exit_code 0 $"($case.name): ($result.run.stderr)"

    assert equal ($result.calls | get args) [
      ["cat" "config"]
      ["backup" "--tag" "docs" "--" "/home/u/docs"]
      ["forget" "--prune" "--keep-daily" "7"]
    ] $case.name

    assert equal $result.calls.0.env {
      RESTIC_REPOSITORY: $fx.repository
      RESTIC_PASSWORD_FILE: $fx.password_file
      RESTIC_CACHE_DIR: $fx.cache_dir
    } $case.name
  }
}

def "test environment precedence layers defaultEnv, environmentFile, and RESTIC vars" [] {
  let fx = (
    setup-fixture
      --config-overrides {
        defaultEnv: {
          RCLONE_TIMEOUT: "5m"
          RCLONE_RETRIES: "5"
          RESTIC_REPOSITORY: "from-default-env"
          RESTIC_CACHE_DIR: "/tmp/from-default-env"
        }
      }
      --env-lines [
        "RCLONE_TIMEOUT=10m"
        "BACKEND_TOKEN=token-from-file"
        "RESTIC_REPOSITORY=from-env-file"
        "RESTIC_PASSWORD_FILE=/tmp/from-env-file-password"
        "RESTIC_CACHE_DIR=/tmp/from-env-file-cache"
      ]
  )

  let env_keys = [
    "RCLONE_TIMEOUT"
    "RCLONE_RETRIES"
    "BACKEND_TOKEN"
    "RESTIC_REPOSITORY"
    "RESTIC_PASSWORD_FILE"
    "RESTIC_CACHE_DIR"
  ]

  let result = (invoke $fx --env-keys $env_keys)
  assert equal $result.run.exit_code 0 $result.run.stderr

  let expected_env = {
    RCLONE_TIMEOUT: "10m"
    RCLONE_RETRIES: "5"
    BACKEND_TOKEN: "token-from-file"
    RESTIC_REPOSITORY: $fx.repository
    RESTIC_PASSWORD_FILE: $fx.password_file
    RESTIC_CACHE_DIR: $fx.cache_dir
  }

  assert equal ($result.calls | get env) [$expected_env $expected_env $expected_env]
}

def "test non-zero non-10 cat config failure aborts before init, backup, and forget" [] {
  let fx = (setup-fixture --config-overrides {commonArgs: ["--retry-lock" "5m"]})

  let result = (
    invoke $fx
      --probe-exit 1
      --probe-stderr "Fatal: wrong password or no key found"
  )

  assert not equal $result.run.exit_code 0
  assert str contains $result.run.stderr "restic cat config failed with exit 1"
  assert str contains $result.run.stderr "Fatal: wrong password or no key found"
  assert equal ($result.calls | get args) [["--retry-lock" "5m" "cat" "config"]]
}
