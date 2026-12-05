#!/usr/bin/env nu

# ==================================================================================================
# Mihomo macOS Application Firewall Whitelist
# ==================================================================================================

const SOCKETFILTERFW = "/usr/libexec/ApplicationFirewall/socketfilterfw"

def run-socketfilterfw [action: string, app: string] {
  let flag = $"--($action)"
  let result = (^$SOCKETFILTERFW $flag $app | complete)
  if $result.exit_code != 0 {
    let detail = (
      [$result.stderr $result.stdout]
      | each { str trim }
      | where { is-not-empty }
      | str join "; "
    )
    print --stderr $"warning: socketfilterfw ($flag) ($app) failed: ($detail)"
  }
}

# Allow the active Mihomo binary through the macOS Application Firewall and prune stale Nix store
# entries left by previous generations.
def main [
  --mihomo-bin: path # Active mihomo executable path
] {
  if not ($SOCKETFILTERFW | path exists) {
    return
  }

  let listed = (^$SOCKETFILTERFW --listapps | complete)
  if $listed.exit_code == 0 {
    let stale = (
      $listed.stdout
      | lines
      | parse --regex '^\d+\s*:\s*(?<app>.+?)\s*$'
      | each { $in.app }
      | where {|app|
        ($app =~ '^/nix/store/[^/]+-mihomo-[^/]+/bin/mihomo$') and ($app != $mihomo_bin)
      }
    )

    for app in $stale {
      run-socketfilterfw "remove" $app
    }
  } else {
    let detail = ($listed.stderr | str trim)
    print --stderr $"warning: socketfilterfw --listapps failed: ($detail)"
  }

  run-socketfilterfw "add" $mihomo_bin
  run-socketfilterfw "unblockapp" $mihomo_bin
}
