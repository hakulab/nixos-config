#!/usr/bin/env nu

# ==================================================================================================
# Feishu CLI Configuration Activation Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "activate-cli-config.nu")

def "test activation writes trimmed app id and secret file reference with restricted modes" [] {
  let dir = (mktemp -d | path expand --strict)
  let app_id_file = ($dir | path join "app-id")
  let app_secret_file = ($dir | path join "app-secret")
  let config_dir = ($dir | path join ".lark-cli")
  let output_file = ($config_dir | path join "config.json")
  "  cli_example_app_id \n" | save --raw $app_id_file
  "example_secret_value\n" | save --raw $app_secret_file

  let run = (
    run-script $SCRIPT
      --app-id-file $app_id_file
      --app-secret-file $app_secret_file
      --output-file $output_file
  )
  assert equal $run.exit_code 0 $run.stderr

  let raw = (open --raw $output_file | into string)
  assert (not ($raw | str contains "example_secret_value"))
  assert equal ($raw | from json) {
    strictMode: "user"
    apps: [
      {
        appId: "cli_example_app_id"
        appSecret: {
          source: "file"
          id: $app_secret_file
        }
        brand: "feishu"
        defaultAs: "user"
        strictMode: "user"
      }
    ]
  }
  assert equal (ls -lD $config_dir | get 0.mode) "rwx------"
  assert equal (ls -l $output_file | get 0.mode) "rw-------"
}

def "test activation preserves existing config untouched" [] {
  let dir = (mktemp -d | path expand --strict)
  let app_id_file = ($dir | path join "app-id")
  let app_secret_file = ($dir | path join "app-secret")
  let output_file = ($dir | path join ".lark-cli/config.json")
  "cli_new_app_id\n" | save --raw $app_id_file
  "new_secret_value\n" | save --raw $app_secret_file
  mkdir ($output_file | path dirname)
  "{\"existing\": true}\n" | save --raw $output_file

  let run = (
    run-script $SCRIPT
      --app-id-file $app_id_file
      --app-secret-file $app_secret_file
      --output-file $output_file
  )
  assert equal $run.exit_code 0 $run.stderr
  assert equal (open --raw $output_file | into string) "{\"existing\": true}\n"
}

def "test activation skips writing when secrets are missing or blank" [] {
  for case in [
    [name app_id app_secret];
    ["missing-app-id" null "secret\n"]
    ["blank-app-id" "  \n\t\n" "secret\n"]
    ["missing-app-secret" "cli_example_app_id\n" null]
  ] {
    let dir = (mktemp -d | path expand --strict)
    let app_id_file = ($dir | path join "app-id")
    let app_secret_file = ($dir | path join "app-secret")
    let config_dir = ($dir | path join ".lark-cli")
    let output_file = ($config_dir | path join "config.json")
    if $case.app_id != null {
      $case.app_id | save --raw $app_id_file
    }
    if $case.app_secret != null {
      $case.app_secret | save --raw $app_secret_file
    }

    let run = (
      run-script $SCRIPT
        --app-id-file $app_id_file
        --app-secret-file $app_secret_file
        --output-file $output_file
    )
    assert equal $run.exit_code 0 $run.stderr

    assert (not ($output_file | path exists)) $case.name
    assert (not ($config_dir | path exists)) $case.name
  }
}
