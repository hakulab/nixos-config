#!/usr/bin/env nu

# ==================================================================================================
# Nushell Repo-Library Fixture
# ==================================================================================================

use env-file.nu [load-env-file]

def main [file: path] {
  load-env-file $file | to json --raw
}
