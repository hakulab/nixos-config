#!/usr/bin/env nu

# ==================================================================================================
# SOPS Recipient Tests
# ==================================================================================================

use std/assert

def stored-recipients [path: path] {
  let contents = (open --raw $path)
  let extension = ($path | path parse | get extension)
  match $extension {
    env | ini => {
      assert not ($contents =~ '(?m)^(?:sops_)?(?:kms|gcp_kms|azure_kv|hc_vault|pgp|key_groups)__')
      $contents | parse --regex '(?m)^(?:sops_)?age__list_\d+__map_recipient\s*=\s*(?<id>age1\w+)$'
      | get id
    }
    _ => {
      let doc = if $extension == yaml { $contents | from yaml } else { $contents | from json }
      let other_backends = [kms gcp_kms azure_kv hc_vault pgp key_groups]
      assert ($doc.sops | select --optional ...$other_backends | values | all { is-empty })
      $doc.sops.age.recipient
    }
  }
}

def main [config: path, secrets: path] {
  let secrets = ($secrets | path expand)
  let contents = (open --raw $config)
  let policy = ($contents | from yaml)
  let keys = ($contents | parse --regex '(?m)^\s*- &(?<name>\w+) (?<id>age1\w+)$'
    | transpose --header-row --as-record)
  assert equal ($keys | values | uniq | sort) ($policy.keys | sort)
  let rules = $policy.creation_rules
  let access = {
    "backup.env": [operator us_1 us_4]
    "beszel.yaml": [macbook operator us_1 us_4]
    "builders-ssh-key": [macbook]
    "corp.yaml": [devvm macbook operator wsl]
    "developer-tools.yaml": [devvm macbook operator wsl]
    "devvm.yaml": [devvm operator]
    "macbook.yaml": [macbook]
    "peertube.env": [operator us_1]
    "rclone.ini": [macbook]
    "servers.yaml": [operator us_1 us_4]
    "us-1.yaml": [operator us_1]
    "us-4.yaml": [operator us_4]
    "wakatime.ini": [macbook wsl]
    "work-tools.yaml": [devvm operator wsl]
    "workstations.yaml": [macbook wsl]
    "wsl.yaml": [wsl]
    "xray/users.json": [operator us_1 us_4]
  }
  let files = (glob --no-dir ($secrets | path join "**/*")
    | each { |file| $file | path relative-to $secrets } | sort)
  assert equal $files ($access | columns | sort) "Every encrypted file needs a recipient policy"

  for entry in ($access | transpose file readers) {
    let file = $entry.file
    let expected = ($entry.readers | each { |name| $keys | get $name } | sort)
    let rules_for_file = ($rules | where { |rule| $"secrets/($file)" =~ $rule.path_regex })
    assert equal ($rules_for_file | length) 1 $"($file) needs one matching creation rule"
    assert equal ($rules_for_file.0.key_groups | length) 1 $"($file) needs one key group"
    assert equal ($rules_for_file.0.key_groups.0 | columns) [age] $"($file) must use age"
    assert equal ($rules_for_file.0.key_groups.0.age | sort) $expected $"Wrong rule for ($file)"
    assert equal (stored-recipients ($secrets | path join $file) | sort) $expected (
      $"Wrong encrypted recipients for ($file)"
    )
  }
}
