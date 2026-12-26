#!/usr/bin/env nu

# ==================================================================================================
# Homebrew Mas Wrapper
# ==================================================================================================

# Wrap `mas` for Homebrew bundle activation so updates and removals stay with the App Store and
# bare `mas list` falls back to `/Applications` when Spotlight omits installed apps.
def --wrapped main [
  --config: path # JSON config with applicationsDir, apps, and masBin
  ...args: string # Arguments passed to mas
] {
  let cfg = (open --raw $config | from json)

  match ($args | get -o 0) {
    "outdated" | "uninstall" => {
      return
    }

    "list" if ($args | length) == 1 => {
      let result = (
        with-env {MAS_NO_AUTO_INDEX: "1"} {
          ^$cfg.masBin ...$args | complete
        }
      )

      let lines = ($result.stdout | lines)
      for line in $lines {
        print $line
      }

      let listed_ids = (
        $lines
        | parse --regex '^\s*(?<id>\d+)\s+'
        | each { $in.id }
      )

      for entry in ($cfg.apps | transpose name id) {
        let id = ($entry.id | into string)
        let app_path = ($cfg.applicationsDir | path join $"($entry.name).app")
        if ($id not-in $listed_ids) and (($app_path | path type) == "dir") {
          print $"($id)  ($entry.name) \(0\)"
        }
      }
    }

    _ => {
      ^$cfg.masBin ...$args
    }
  }
}
