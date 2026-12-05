#!/usr/bin/env nu

# ==================================================================================================
# Mihomo macOS Application Firewall Whitelist
# ==================================================================================================

const DEFAULT_SOCKETFILTERFW = "/usr/libexec/ApplicationFirewall/socketfilterfw"

def format-failure [result: record] {
  [$result.stderr $result.stdout]
  | each { str trim }
  | where { is-not-empty }
  | str join "; "
}

def run-socketfilterfw [socketfilterfw: path, action: string, app: string] {
  let flag = $"--($action)"
  let result = (^$socketfilterfw $flag $app | complete)
  if $result.exit_code != 0 {
    let detail = (format-failure $result)
    print --stderr $"warning: socketfilterfw ($flag) ($app) failed: ($detail)"
  }
}

# Allow the active Mihomo binary through the macOS Application Firewall before launchd starts, or
# prune stale Nix store entries left by previous generations afterward.
def main [
  action: string # One of allow or prune
  --mihomo-bin: path # Active mihomo executable path
] {
  if $action not-in ["allow" "prune"] {
    error make {msg: "Expected allow or prune"}
  }

  let socketfilterfw = ($env.SOCKETFILTERFW? | default $DEFAULT_SOCKETFILTERFW)
  if not ($socketfilterfw | path exists) {
    return
  }

  match $action {
    "allow" => {
      run-socketfilterfw $socketfilterfw "add" $mihomo_bin
      run-socketfilterfw $socketfilterfw "unblockapp" $mihomo_bin
    }

    "prune" => {
      let listed = (^$socketfilterfw --listapps | complete)
      if $listed.exit_code != 0 {
        let detail = (format-failure $listed)
        print --stderr $"warning: socketfilterfw --listapps failed: ($detail)"
        return
      }

      let stale = (
        $listed.stdout
        | lines
        | parse --regex '^\s*\d+\s*:\s*(?<app>.+?)(?:\s+\([^)]*\))?\s*$'
        | each { $in.app }
        | where {|app|
          ($app =~ '^/nix/store/[^/]+-mihomo-[^/]+/bin/mihomo$') and ($app != $mihomo_bin)
        }
      )

      for app in $stale {
        run-socketfilterfw $socketfilterfw "remove" $app
      }
    }
  }
}
