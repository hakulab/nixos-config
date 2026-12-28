#!/usr/bin/env nu

# ==================================================================================================
# mihomo Stub
# ==================================================================================================
# Stands in for `mihomo -t` config validation in the update tests.
# ==================================================================================================

def --wrapped main [...args: string] {
  if "-t" not-in $args {
    error make {msg: $"unexpected mihomo arguments: ($args | str join " ")"}
  }
  exit ($env.STUB_MIHOMO_STATUS | into int)
}
