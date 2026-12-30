#!/usr/bin/env nu

# ==================================================================================================
# Nix Deployment Wrapper
# ==================================================================================================

def config-dir []: nothing -> path {
  let config_home = if ($env.XDG_CONFIG_HOME? | is-not-empty) {
    $env.XDG_CONFIG_HOME
  } else {
    ($env.HOME? | default $nu.home-dir) | path join ".config"
  }
  $config_home | path join "nixos-config"
}

def read-overlay-dir []: nothing -> oneof<path, nothing> {
  let config_file = ((config-dir) | path join "overlay")
  if not ($config_file | path exists) {
    return null
  }

  let raw = (
    open --raw $config_file
    | into string
    | str trim
  )
  if ($raw | is-empty) {
    return null
  }

  let expanded = ($raw | path expand)
  if not ($expanded | path exists) {
    error make {msg: $"Configured overlay flake path does not exist: ($raw)"}
  }

  let real = ($expanded | path expand --strict)
  if ($real | path type) != "dir" or not ($real | path join "flake.nix" | path exists) {
    error make {msg: $"Configured overlay path is not a flake directory: ($raw)"}
  }

  $real
}

def has-overlay-input [overlay_dir: path, input_name: string]: nothing -> bool {
  let lock_file = ($overlay_dir | path join "flake.lock")
  if not ($lock_file | path exists) {
    return false
  }

  let lock = (open --raw $lock_file | from json)
  let inputs = (
    $lock
    | get -o nodes
    | get -o ($lock.root? | default "root")
    | get -o inputs
    | default {}
  )
  $inputs has $input_name
}

def is-nixos-config-checkout [dir: path]: nothing -> bool {
  let repo_file = ((config-dir) | path join "repository")
  if ($repo_file | path exists) {
    let repo = (
      open --raw $repo_file
      | into string
      | str trim
      | path expand
    )
    if ($repo | path exists) and $dir == ($repo | path expand --strict) {
      return true
    }
  }

  (
    ($dir | path join "flake.nix" | path exists)
    and ($dir | path join "hosts" | path exists)
    and ($dir | path join "home" | path exists)
    and (not (has-overlay-input $dir "nixos-config"))
  )
}

def resolve-delegation []: nothing -> record {
  let overlay = (read-overlay-dir)
  let cwd = ($env.PWD | path expand --strict)
  if $overlay == null or $cwd == $overlay {
    return {
      overlay: null
      cwd: $cwd
      override: false
    }
  }

  print --stderr $"Using overlay flake: ($overlay)"
  {
    overlay: $overlay
    cwd: $cwd
    override: ((is-nixos-config-checkout $cwd) and (has-overlay-input $overlay "nixos-config"))
  }
}

def has-flag [args: list<string>, predicate: closure]: nothing -> bool {
  for arg in $args {
    if $arg == "--" {
      return false
    }
    if (do $predicate $arg) {
      return true
    }
  }
  false
}

def run-nh [
  subcommand: string
  flake_config: string
  post_switch: list<string>
  args: list<string>
] {
  let target = (resolve-delegation)
  if $target.overlay == null {
    ^nh $subcommand switch $".#($flake_config)" ...$args
  } else if $target.override {
    (
      ^nh $subcommand switch
        --override-input "nixos-config" $"path:($target.cwd)"
        $"($target.overlay)#($flake_config)"
        ...$args
    )
  } else {
    ^nh $subcommand switch $"($target.overlay)#($flake_config)" ...$args
  }

  let non_applying = (has-flag $args {|arg| $arg in ["-h" "--help" "-n" "--dry"] })
  if not $non_applying {
    for cmd in $post_switch {
      ^$cmd
    }
  }
}

def run-colmena [args: list<string>] {
  let explicit_target = (
    has-flag $args {|arg|
      $arg in ["--on" "-h" "--help"] or ($arg | str starts-with "--on=")
    }
  )
  let apply_args = if $explicit_target {
    $args
  } else {
    ["--on" "@always-on" ...$args]
  }

  let explicit_config = (
    has-flag $args {|arg|
      ($arg | str starts-with "-f") or $arg == "--config" or ($arg | str starts-with "--config=")
    }
  )
  if $explicit_config {
    ^colmena apply ...$apply_args
    return
  }

  let target = (resolve-delegation)
  if $target.overlay == null {
    ^colmena apply ...$apply_args
    return
  }

  if $target.override {
    print --stderr "Note: colmena uses the overlay's locked nixos-config (no --override-input)."
  }

  ^colmena apply -f ($target.overlay | path join "flake.nix") ...$apply_args
}

# Run nixsw or nixdp, delegating to an optional downstream overlay flake when configured.
def --wrapped main [
  ...args: string # Arguments forwarded to nh or colmena
] {
  let config_path = ($env.NIX_DEPLOY_CONFIG? | default "")
  if ($config_path | is-empty) {
    error make {msg: "NIX_DEPLOY_CONFIG is not set"}
  }

  let cfg = (open --raw $config_path | from json)
  let post_switch = ($cfg.postSwitchCommands? | default [])

  match $cfg.mode {
    "nh-darwin" => { run-nh "darwin" $cfg.flakeConfigName $post_switch $args }
    "nh-os" => { run-nh "os" $cfg.flakeConfigName $post_switch $args }
    "colmena" => { run-colmena $args }
    _ => { error make {msg: $"Unknown deploy mode: ($cfg.mode)"} }
  }
}
