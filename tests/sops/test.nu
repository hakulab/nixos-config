#!/usr/bin/env nu

# ==================================================================================================
# SOPS Recipient Tests
# ==================================================================================================

use std/assert

# SOPS flattens metadata into individual keys in dotenv and INI files.
def stored-recipients [file: path]: nothing -> list<string> {
  let extension = ($file | path parse | get extension)
  let contents = (open --raw $file)
  if $extension in ["env" "ini"] {
    assert not ($contents =~ '(?m)^(?:sops_)?(?:kms|gcp_kms|azure_kv|hc_vault|pgp|key_groups)__')

    $contents
    | parse --regex '(?m)^(?:sops_)?age__list_\d+__map_recipient[ \t]*=[ \t]*(?<recipient>[^\r\n]+)'
    | get recipient
  } else {
    let doc = if $extension == "yaml" {
      $contents | from yaml
    } else {
      $contents | from json
    }
    let other_backends = ["kms" "gcp_kms" "azure_kv" "hc_vault" "pgp" "key_groups"]
    assert (
      $doc.sops
      | select --optional ...$other_backends
      | values
      | all { is-empty }
    )

    $doc.sops.age.recipient
  }
}

# Check each encrypted file against its SOPS creation rule.
def main [config: path, secrets: path] {
  let rules = (
    open --raw $config
    | from yaml
    | get creation_rules
  )
  let dir = ($secrets | path expand)
  for file in (glob --no-dir ($dir | path join "**/*")) {
    let path = ("secrets" | path join ($file | path relative-to $dir))
    let matches = ($rules | where {|rule| $path =~ $rule.path_regex })
    assert equal ($matches | length) 1 $"Expected one creation rule for ($path)"

    let groups = $matches.0.key_groups
    assert equal ($groups | length) 1 $"Expected one key group for ($path)"
    assert equal ($groups.0 | columns) ["age"] $"Expected age recipients for ($path)"
    assert equal (stored-recipients $file | sort) ($groups.0.age | sort) $"Rekey ($path)"
  }
}
