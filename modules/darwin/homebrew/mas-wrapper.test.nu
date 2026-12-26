#!/usr/bin/env nu

# ==================================================================================================
# Homebrew Mas Wrapper Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "mas-wrapper.nu")

def invoke-wrapper [
  argv: list<string>
  apps: record
  installed: list<string> = []
  --stdout: string = ""
  --status: int = 0
]: nothing -> record {
  let dir = (mktemp -d)
  let apps_dir = ($dir | path join "Applications")
  mkdir $apps_dir
  for name in $installed {
    mkdir ($apps_dir | path join $"($name).app")
  }

  let log = ($dir | path join "calls.jsonl")
  touch $log

  let config_file = ($dir | path join "mas.json")
  {
    applicationsDir: $apps_dir
    apps: $apps
    masBin: ($env.NU_TEST_STUBS | path join "mas")
  }
  | to json
  | save --force $config_file

  let run = with-env {
    MAS_NO_AUTO_INDEX: null
    STUB_LOG: $log
    STUB_STDOUT: $stdout
    STUB_STATUS: ($status | into string)
  } {
    run-script $SCRIPT --config $config_file ...$argv
  }

  {
    run: $run
    calls: (open --raw $log | from json --objects)
  }
}

def "test outdated and uninstall exit 0 without calling mas" [] {
  for subcmd in ["outdated" "uninstall"] {
    let res = (invoke-wrapper [$subcmd] {"Bitwarden": 1352778147})
    assert equal $res.run.exit_code 0 $subcmd
    assert equal $res.run.stdout "" $subcmd
    assert equal $res.calls [] $subcmd
  }
}

def "test bare list falls back to installed app bundles with exact id deduplication" [] {
  let apps = {
    "Short": 123
    "Long": 1234
    "Windows App": 1295203466
    "Missing": 9999
  }

  let partial = (
    invoke-wrapper [list] $apps ["Short" "Long" "Windows App"] --stdout "  1234  Long (2.1.0)\n"
  )
  assert equal $partial.run.exit_code 0 $partial.run.stderr
  assert equal ($partial.run.stdout | lines) [
    "  1234  Long (2.1.0)"
    "123  Short (0)"
    "1295203466  Windows App (0)"
  ]

  let empty = (invoke-wrapper [list] $apps ["Windows App"] --status 1)
  assert equal $empty.run.exit_code 0 $empty.run.stderr
  assert equal ($empty.run.stdout | lines) ["1295203466  Windows App (0)"]
  assert equal $empty.calls [
    {
      args: [list]
      mas_no_auto_index: "1"
    }
  ]
}

def "test non-bare list and other subcommands pass through unchanged" [] {
  let apps = {"Windows App": 1295203466}

  for argv in [[list --json] [list "123"]] {
    let res = (invoke-wrapper $argv $apps ["Windows App"] --stdout "[]\n")
    assert equal $res.run.exit_code 0
    assert equal $res.run.stdout "[]\n"
    assert equal $res.calls [
      {
        args: $argv
        mas_no_auto_index: null
      }
    ]
  }

  let install = (invoke-wrapper [install "12345"] $apps --stdout "err\n" --status 42)
  assert equal $install.run.exit_code 42
  assert equal $install.run.stdout "err\n"
  assert equal $install.calls [
    {
      args: [install "12345"]
      mas_no_auto_index: null
    }
  ]
}
