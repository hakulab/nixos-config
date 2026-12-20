#!/usr/bin/env nu

# ==================================================================================================
# Nix Deployment Wrapper
# ==================================================================================================

def overlay-config-path []: nothing -> path {
  let config_home = if ($env.XDG_CONFIG_HOME? | is-not-empty) {
    $env.XDG_CONFIG_HOME
  } else {
    ($env.HOME? | default $nu.home-dir) | path join ".config"
  }
  $config_home | path join "nixos-config/overlay"
}

def read-overlay-dir []: nothing -> oneof<path, nothing> {
  let config_file = (overlay-config-path)
  if not ($config_file | path exists) {
    return null
  }

  let raw = (open --raw $config_file | into string | str trim)
  if ($raw | is-empty) {
    return null
  }

  let home = ($env.HOME? | default $nu.home-dir)
  let resolved = if $raw == "~" {
    $home
  } else if ($raw | str starts-with "~/") {
    $home | path join ($raw | str substring 2..)
  } else {
    $raw
  }

  let expanded = ($resolved | path expand)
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

  let lock = try {
    open --raw $lock_file | from json
  } catch {
    return false
  }

  if not ($lock | describe | str starts-with "record") {
    return false
  }

  let root_name = ($lock | get -o root | default "root")
  let inputs = try {
    $lock | get -o nodes | get -o $root_name | get -o inputs
  } catch {
    null
  }

  if ($inputs == null) or not ($inputs | describe | str starts-with "record") {
    return false
  }

  $input_name in ($inputs | columns)
}

def is-nixos-config-checkout [dir: path]: nothing -> bool {
  (
    ($dir | path join "flake.nix" | path exists)
    and ($dir | path join "hosts" | path exists)
    and ($dir | path join "home" | path exists)
    and (not (has-overlay-input $dir "nixos-config"))
  )
}

def is-nh-non-applying [args: list<string>]: nothing -> bool {
  for arg in $args {
    if $arg == "--" {
      return false
    }
    if $arg in ["-h" "--help" "-n" "--dry"] {
      return true
    }
  }
  false
}

def has-colmena-config-flag [args: list<string>]: nothing -> bool {
  for arg in $args {
    if $arg == "--" {
      return false
    }
    if (
      ($arg | str starts-with "-f")
      or $arg == "--config"
      or ($arg | str starts-with "--config=")
    ) {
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
  let overlay_dir = (read-overlay-dir)
  let cwd = ($env.PWD | path expand --strict)

  let nh_args = if $overlay_dir == null or $cwd == $overlay_dir {
    [$subcommand switch $".#($flake_config)" ...$args]
  } else {
    print --stderr $"Using overlay flake: ($overlay_dir)"
    if (is-nixos-config-checkout $cwd) and (has-overlay-input $overlay_dir "nixos-config") {
      [
        $subcommand
        switch
        --override-input
        nixos-config
        $"path:($cwd)"
        $"($overlay_dir)#($flake_config)"
        ...$args
      ]
    } else {
      [$subcommand switch $"($overlay_dir)#($flake_config)" ...$args]
    }
  }

  ^nh ...$nh_args

  if not (is-nh-non-applying $args) {
    for cmd in $post_switch {
      ^$cmd
    }
  }
}

def run-colmena [args: list<string>] {
  if (has-colmena-config-flag $args) {
    ^colmena apply ...$args
    return
  }

  let overlay_dir = (read-overlay-dir)
  if $overlay_dir == null {
    ^colmena apply ...$args
    return
  }

  let cwd = ($env.PWD | path expand --strict)
  if $cwd == $overlay_dir {
    ^colmena apply ...$args
    return
  }

  print --stderr $"Using overlay flake: ($overlay_dir)"
  if (is-nixos-config-checkout $cwd) and (has-overlay-input $overlay_dir "nixos-config") {
    print --stderr (
      "Note: colmena does not support --override-input; "
      + "using the overlay's locked nixos-config input."
    )
  }

  ^colmena apply -f ($overlay_dir | path join "flake.nix") ...$args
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
  match $cfg.mode {
    "nh-darwin" => {
      run-nh "darwin" $cfg.flakeConfigName ($cfg | get -o postSwitchCommands | default []) $args
    }

    "nh-os" => {
      run-nh "os" $cfg.flakeConfigName ($cfg | get -o postSwitchCommands | default []) $args
    }

    "colmena" => {
      run-colmena $args
    }

    _ => {
      error make {msg: $"Unknown deploy mode: ($cfg.mode)"}
    }
  }
}
