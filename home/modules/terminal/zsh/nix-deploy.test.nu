#!/usr/bin/env nu

# ==================================================================================================
# Nix Deployment Wrapper Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "nix-deploy.nu")

def make-overlay [dir: path, --with-nixos-config-input]: nothing -> path {
  mkdir $dir
  "{}" | save --raw ($dir | path join "flake.nix")
  if $with_nixos_config_input {
    {
      root: "root"
      nodes: {
        root: {
          inputs: {
            nixos-config: "nixos-config"
          }
        }
      }
    }
    | to json
    | save --raw ($dir | path join "flake.lock")
  }
  $dir | path expand --strict
}

def make-nixos-config-checkout [dir: path]: nothing -> path {
  mkdir ($dir | path join "hosts")
  mkdir ($dir | path join "home")
  "{}" | save --raw ($dir | path join "flake.nix")
  $dir | path expand --strict
}

def run-deploy [
  deploy_config: record
  cwd: path
  argv: list<string> = []
  --overlay: string
  --nh-exit: int = 0
]: nothing -> record {
  let tmp = (mktemp -d | path expand --strict)
  let xdg_config = ($tmp | path join "xdg")
  let log = ($tmp | path join "stub.log")
  let config_file = ($tmp | path join "deploy.json")

  "" | save --raw $log
  $deploy_config | to json | save --raw $config_file

  if $overlay != null {
    mkdir ($xdg_config | path join "nixos-config")
    $overlay | save --raw ($xdg_config | path join "nixos-config/overlay")
  }

  let run = (
    with-env {
      PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
      XDG_CONFIG_HOME: $xdg_config
      NIX_DEPLOY_CONFIG: $config_file
      STUB_LOG: $log
      STUB_NH_EXIT: ($nh_exit | into string)
    } {
      cd $cwd
      run-script $SCRIPT ...$argv
    }
  )

  {
    run: $run
    calls: (open --raw $log | from json --objects)
  }
}

def "test nixsw without overlay runs nh directly and forwards arguments" [] {
  let root = (mktemp -d | path expand --strict)
  let cfg = {
    mode: "nh-darwin"
    flakeConfigName: "macbook"
    postSwitchCommands: []
  }

  for overlay in [null "  \n\t "] {
    let result = (run-deploy $cfg $root [--dry -- --show-trace] --overlay $overlay)
    assert equal $result.run.exit_code 0 $result.run.stderr
    assert equal $result.run.stderr ""
    assert equal $result.calls [
      {
        command: "nh"
        cwd: $root
        args: [darwin switch ".#macbook" --dry -- --show-trace]
      }
    ]
  }
}

def "test nixsw inside overlay directory runs directly without override" [] {
  let root = (mktemp -d | path expand --strict)
  let overlay = (make-overlay ($root | path join "overlay") --with-nixos-config-input)
  let symlink = ($root | path join "overlay-link")
  ^ln -s $overlay $symlink

  let cfg = {
    mode: "nh-darwin"
    flakeConfigName: "macbook"
    postSwitchCommands: []
  }

  let result = (run-deploy $cfg $symlink [--dry] --overlay $"($overlay)\n")
  assert equal $result.run.exit_code 0 $result.run.stderr
  assert equal $result.run.stderr ""
  assert equal $result.calls [
    {
      command: "nh"
      cwd: $overlay
      args: [darwin switch ".#macbook" --dry]
    }
  ]
}

def "test nixsw from nixos-config checkout overrides nixos-config input" [] {
  let root = (mktemp -d | path expand --strict)
  let overlay = (make-overlay ($root | path join "overlay") --with-nixos-config-input)
  let checkout = (make-nixos-config-checkout ($root | path join "nixos-config"))

  let cfg = {
    mode: "nh-darwin"
    flakeConfigName: "macbook"
    postSwitchCommands: []
  }

  let result = (
    run-deploy $cfg $checkout [--dry -- --show-trace] --overlay $"($overlay)\n"
  )
  assert equal $result.run.exit_code 0 $result.run.stderr
  assert ($result.run.stderr | str contains $"Using overlay flake: ($overlay)")
  assert equal $result.calls [
    {
      command: "nh"
      cwd: $checkout
      args: [
        darwin
        switch
        --override-input
        nixos-config
        $"path:($checkout)"
        $"($overlay)#macbook"
        --dry
        --
        --show-trace
      ]
    }
  ]
}

def "test nixsw from unrelated directory delegates without overriding input" [] {
  let root = (mktemp -d | path expand --strict)
  let overlay = (make-overlay ($root | path join "overlay") --with-nixos-config-input)
  let other_repo = ($root | path join "other-repo")
  mkdir $other_repo
  "{}" | save --raw ($other_repo | path join "flake.nix")

  let cfg = {
    mode: "nh-darwin"
    flakeConfigName: "macbook"
    postSwitchCommands: []
  }

  let result = (run-deploy $cfg $other_repo [--ask] --overlay $overlay)
  assert equal $result.run.exit_code 0 $result.run.stderr
  assert ($result.run.stderr | str contains $"Using overlay flake: ($overlay)")
  assert equal $result.calls [
    {
      command: "nh"
      cwd: $other_repo
      args: [darwin switch $"($overlay)#macbook" --ask]
    }
  ]
}

def "test nixsw on linux runs post-switch commands only on success" [] {
  let root = (mktemp -d | path expand --strict)
  let cfg = {
    mode: "nh-os"
    flakeConfigName: "wsl"
    postSwitchCommands: [post-switch-hook]
  }

  let ok = (run-deploy $cfg $root [--dry])
  assert equal $ok.run.exit_code 0 $ok.run.stderr
  assert equal $ok.calls [
    {
      command: "nh"
      cwd: $root
      args: [os switch ".#wsl" --dry]
    }
    {
      command: "post-switch-hook"
      args: []
    }
  ]

  let failed = (run-deploy $cfg $root [--dry] --nh-exit 42)
  assert equal $failed.run.exit_code 42
  assert equal $failed.calls [
    {
      command: "nh"
      cwd: $root
      args: [os switch ".#wsl" --dry]
    }
  ]
}

def "test nixsw errors when configured overlay path does not exist" [] {
  let root = (mktemp -d | path expand --strict)
  let missing = ($root | path join "does-not-exist")
  let cfg = {
    mode: "nh-darwin"
    flakeConfigName: "macbook"
    postSwitchCommands: []
  }

  let result = (run-deploy $cfg $root [] --overlay $missing)
  assert ($result.run.exit_code != 0)
  assert ($result.run.stderr | str contains "Configured overlay flake path does not exist")
  assert equal $result.calls []
}

def "test nixdp without overlay or inside overlay runs colmena directly" [] {
  let root = (mktemp -d | path expand --strict)
  let overlay = (make-overlay ($root | path join "overlay") --with-nixos-config-input)
  let cfg = {mode: "colmena"}

  let no_overlay = (run-deploy $cfg $root [--on us-4])
  assert equal $no_overlay.run.exit_code 0 $no_overlay.run.stderr
  assert equal $no_overlay.run.stderr ""
  assert equal $no_overlay.calls [
    {
      command: "colmena"
      cwd: $root
      args: [apply --on us-4]
    }
  ]

  let in_overlay = (run-deploy $cfg $overlay [--on us-4] --overlay $overlay)
  assert equal $in_overlay.run.exit_code 0 $in_overlay.run.stderr
  assert equal $in_overlay.run.stderr ""
  assert equal $in_overlay.calls [
    {
      command: "colmena"
      cwd: $overlay
      args: [apply --on us-4]
    }
  ]
}

def "test nixdp delegates to overlay flake and notes locked input in checkout" [] {
  let root = (mktemp -d | path expand --strict)
  let overlay = (make-overlay ($root | path join "overlay") --with-nixos-config-input)
  let checkout = (make-nixos-config-checkout ($root | path join "nixos-config"))
  let other = ($root | path join "other")
  mkdir $other
  let cfg = {mode: "colmena"}
  let overlay_flake = ($overlay | path join "flake.nix")

  let from_checkout = (run-deploy $cfg $checkout [--on us-4] --overlay $overlay)
  assert equal $from_checkout.run.exit_code 0 $from_checkout.run.stderr
  assert ($from_checkout.run.stderr | str contains $"Using overlay flake: ($overlay)")
  assert ($from_checkout.run.stderr | str contains "does not support --override-input")
  assert equal $from_checkout.calls [
    {
      command: "colmena"
      cwd: $checkout
      args: [apply -f $overlay_flake --on us-4]
    }
  ]

  let from_other = (run-deploy $cfg $other [--on @cloudcone] --overlay $overlay)
  assert equal $from_other.run.exit_code 0 $from_other.run.stderr
  assert ($from_other.run.stderr | str contains $"Using overlay flake: ($overlay)")
  assert (not ($from_other.run.stderr | str contains "does not support --override-input"))
  assert equal $from_other.calls [
    {
      command: "colmena"
      cwd: $other
      args: [apply -f $overlay_flake --on "@cloudcone"]
    }
  ]
}

def "test nixdp honors explicit config flag without overriding it" [] {
  let root = (mktemp -d | path expand --strict)
  let overlay = (make-overlay ($root | path join "overlay") --with-nixos-config-input)
  let cfg = {mode: "colmena"}

  for flag_args in [[-f ./custom/flake.nix] [--config=./custom/flake.nix]] {
    let result = (run-deploy $cfg $root $flag_args --overlay $overlay)
    assert equal $result.run.exit_code 0 $result.run.stderr
    assert equal $result.run.stderr ""
    assert equal $result.calls [
      {
        command: "colmena"
        cwd: $root
        args: ([apply] | append $flag_args)
      }
    ]
  }
}
