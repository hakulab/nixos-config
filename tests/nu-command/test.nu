#!/usr/bin/env nu

# ==================================================================================================
# Nushell Command Test
# ==================================================================================================

use std/assert

def main [configured: path, plain: path, with_lib: path, bundled: path, repo_bundled: path] {
  assert equal (^$configured | from json) {
    config: {
      name: "adapter"
      nested: {value: 2}
    }
    mode: "fast"
    count: 3
  }

  assert equal (^$plain | from json) {
    config: null
    mode: null
    count: null
  }

  assert equal (^$with_lib | str trim) "hello adapter"
  assert equal (^$bundled | from json) {}

  let env_file = (mktemp)
  "HOST=example.com\nPORT=\"8080\"\n" | save --force $env_file
  let loaded = (^$repo_bundled $env_file | from json)
  rm $env_file
  assert equal $loaded {
    HOST: "example.com"
    PORT: "8080"
  }
}
