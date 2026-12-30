#!/usr/bin/env nu

# ==================================================================================================
# Nix Deployment Wrapper Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "nix-deploy.nu")

const DARWIN_CFG = {
  mode: "nh-darwin"
  flakeConfigName: "macbook"
  postSwitchCommands: []
}

const LINUX_CFG = {
  mode: "nh-os"
  flakeConfigName: "wsl"
  postSwitchCommands: [post-switch-hook]
}

const COLMENA_CFG = {
  mode: "colmena"
}

def make-overlay [dir: path, --with-nixos-config-input]: nothing -> path {
  mkdir $dir
  "{}" | save --force --raw ($dir | path join "flake.nix")
  if $with_nixos_config_input {
    {
      root: "root"
      nodes: {
        root: {
          inputs: {nixos-config: "nixos-config"}
        }
      }
    }
    | to json
    | save --force --raw ($dir | path join "flake.lock")
  }
  $dir | path expand --strict
}

def make-nixos-config-checkout [dir: path]: nothing -> path {
  mkdir ($dir | path join "hosts")
  mkdir ($dir | path join "home")
  "{}" | save --force --raw ($dir | path join "flake.nix")
  $dir | path expand --strict
}

def run-deploy [
  deploy_config: record
  cwd: path
  argv: list<string> = []
  --overlay: string
  --home: string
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

  let env_overrides = (
    {
      PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
      XDG_CONFIG_HOME: $xdg_config
      NIX_DEPLOY_CONFIG: $config_file
      STUB_LOG: $log
      STUB_NH_EXIT: ($nh_exit | into string)
    }
    | if $home != null { insert HOME $home } else { $in }
  )

  let run = (
    with-env $env_overrides {
      cd $cwd
      run-script $SCRIPT ...$argv
    }
  )

  {
    run: $run
    calls: (open --raw $log | from json --objects)
  }
}

def "test nixsw overlay routing" [] {
  let root = (mktemp -d | path expand --strict)
  let overlay = (make-overlay ($root | path join "overlay") --with-nixos-config-input)
  let overlay_link = ($root | path join "overlay-link")
  ^ln -s $overlay $overlay_link
  let plain_overlay = (make-overlay ($root | path join "plain-overlay"))
  let checkout = (make-nixos-config-checkout ($root | path join "nixos-config"))
  let overlay_wt = (make-nixos-config-checkout ($root | path join "overlay-wt"))
  let _ = (make-overlay $overlay_wt --with-nixos-config-input)
  let other_repo = ($root | path join "other-repo")
  mkdir $other_repo
  "{}" | save --raw ($other_repo | path join "flake.nix")

  let notice = $"Using overlay flake: ($overlay)\n"
  let plain_notice = $"Using overlay flake: ($plain_overlay)\n"

  let cases = [
    {
      name: "no-overlay"
      cwd: $root
      argv: [--dry -- --show-trace]
      overlay: null
      home: null
      expected_cwd: $root
      expected_args: [darwin switch ".#macbook" --dry -- --show-trace]
      expected_stderr: ""
    }
    {
      name: "blank-overlay"
      cwd: $root
      argv: [--dry]
      overlay: "  \n\t "
      home: null
      expected_cwd: $root
      expected_args: [darwin switch ".#macbook" --dry]
      expected_stderr: ""
    }
    {
      name: "inside-symlink"
      cwd: $overlay_link
      argv: [--dry]
      overlay: $"($overlay)\n"
      home: null
      expected_cwd: $overlay
      expected_args: [darwin switch ".#macbook" --dry]
      expected_stderr: ""
    }
    {
      name: "from-checkout"
      cwd: $checkout
      argv: [--dry -- --show-trace]
      overlay: $"($overlay)\n"
      home: null
      expected_cwd: $checkout
      expected_args: [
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
      expected_stderr: $notice
    }
    {
      name: "from-other-repo"
      cwd: $other_repo
      argv: [--ask]
      overlay: $overlay
      home: null
      expected_cwd: $other_repo
      expected_args: [darwin switch $"($overlay)#macbook" --ask]
      expected_stderr: $notice
    }
    {
      name: "from-overlay-wt"
      cwd: $overlay_wt
      argv: []
      overlay: $overlay
      home: null
      expected_cwd: $overlay_wt
      expected_args: [darwin switch $"($overlay)#macbook"]
      expected_stderr: $notice
    }
    {
      name: "without-input"
      cwd: $checkout
      argv: []
      overlay: $plain_overlay
      home: null
      expected_cwd: $checkout
      expected_args: [darwin switch $"($plain_overlay)#macbook"]
      expected_stderr: $plain_notice
    }
    {
      name: "tilde-overlay"
      cwd: $other_repo
      argv: []
      overlay: "~/overlay\n"
      home: $root
      expected_cwd: $other_repo
      expected_args: [darwin switch $"($overlay)#macbook"]
      expected_stderr: $notice
    }
  ]

  for case in $cases {
    let result = (
      run-deploy $DARWIN_CFG $case.cwd $case.argv --overlay $case.overlay --home $case.home
    )
    assert equal $result.run.exit_code 0 $"($case.name): ($result.run.stderr)"
    assert equal $result.run.stderr $case.expected_stderr $case.name
    assert equal $result.calls [
      {
        command: "nh"
        cwd: $case.expected_cwd
        args: $case.expected_args
      }
    ] $case.name
  }
}

def "test nixsw post-switch hooks" [] {
  let root = (mktemp -d | path expand --strict)
  let cases = [
    [argv nh_exit expect_hook];
    [[] 0 true]
    [["--help"] 0 false]
    [["-h"] 0 false]
    [["--dry"] 0 false]
    [["-n"] 0 false]
    [[] 42 false]
  ]

  for case in $cases {
    let result = (run-deploy $LINUX_CFG $root $case.argv --nh-exit $case.nh_exit)
    let nh_call = {
      command: "nh"
      cwd: $root
      args: ([os switch ".#wsl"] | append $case.argv)
    }
    let hook_call = {
      command: "post-switch-hook"
      args: []
    }
    let expected_calls = if $case.expect_hook { [$nh_call $hook_call] } else { [$nh_call] }

    assert equal $result.run.exit_code $case.nh_exit
    assert equal $result.calls $expected_calls
  }
}

def "test invalid overlay path fails" [] {
  let root = (mktemp -d | path expand --strict)
  let regular_file = ($root | path join "not-a-dir")
  "hello" | save --raw $regular_file
  let empty_dir = ($root | path join "no-flake-dir")
  mkdir $empty_dir

  let cases = [
    [overlay expected_error];
    [($root | path join "does-not-exist") "Configured overlay flake path does not exist"]
    [$regular_file "Configured overlay path is not a flake directory"]
    [$empty_dir "Configured overlay path is not a flake directory"]
  ]

  for case in $cases {
    let result = (run-deploy $DARWIN_CFG $root [] --overlay $case.overlay)
    assert ($result.run.exit_code != 0)
    assert ($result.run.stderr | str contains $case.expected_error)
    assert equal $result.calls []
  }
}

def "test nixdp overlay routing" [] {
  let root = (mktemp -d | path expand --strict)
  let overlay = (make-overlay ($root | path join "overlay") --with-nixos-config-input)
  let overlay_flake = ($overlay | path join "flake.nix")
  let checkout = (make-nixos-config-checkout ($root | path join "nixos-config"))
  let other = ($root | path join "other")
  mkdir $other

  let notice = $"Using overlay flake: ($overlay)\n"
  let locked_note = "Note: colmena uses the overlay's locked nixos-config (no --override-input).\n"

  let cases = [
    {
      name: "bare-default-target"
      cwd: $root
      argv: []
      overlay: null
      expected_args: [apply --on "@always-on"]
      expected_stderr: ""
    }
    {
      name: "on-equals-on-demand"
      cwd: $root
      argv: ["--on=@on-demand"]
      overlay: null
      expected_args: [apply "--on=@on-demand"]
      expected_stderr: ""
    }
    {
      name: "help-skips-default-target"
      cwd: $root
      argv: [--help]
      overlay: null
      expected_args: [apply --help]
      expected_stderr: ""
    }
    {
      name: "no-overlay"
      cwd: $root
      argv: [--on us-4]
      overlay: null
      expected_args: [apply --on us-4]
      expected_stderr: ""
    }
    {
      name: "in-overlay"
      cwd: $overlay
      argv: [--on us-4]
      overlay: $overlay
      expected_args: [apply --on us-4]
      expected_stderr: ""
    }
    {
      name: "from-checkout"
      cwd: $checkout
      argv: [--on us-4]
      overlay: $overlay
      expected_args: [apply -f $overlay_flake --on us-4]
      expected_stderr: $"($notice)($locked_note)"
    }
    {
      name: "from-other"
      cwd: $other
      argv: [--on "@cloudcone"]
      overlay: $overlay
      expected_args: [apply -f $overlay_flake --on "@cloudcone"]
      expected_stderr: $notice
    }
    {
      name: "explicit-short"
      cwd: $root
      argv: [-f ./custom/flake.nix]
      overlay: $overlay
      expected_args: [apply --on "@always-on" -f ./custom/flake.nix]
      expected_stderr: ""
    }
    {
      name: "explicit-attached"
      cwd: $root
      argv: [-f./custom/flake.nix]
      overlay: $overlay
      expected_args: [apply --on "@always-on" -f./custom/flake.nix]
      expected_stderr: ""
    }
    {
      name: "explicit-long"
      cwd: $root
      argv: [--config=./custom/flake.nix]
      overlay: $overlay
      expected_args: [apply --on "@always-on" --config=./custom/flake.nix]
      expected_stderr: ""
    }
  ]

  for case in $cases {
    let result = (run-deploy $COLMENA_CFG $case.cwd $case.argv --overlay $case.overlay)
    assert equal $result.run.exit_code 0 $"($case.name): ($result.run.stderr)"
    assert equal $result.run.stderr $case.expected_stderr $case.name
    assert equal $result.calls [
      {
        command: "colmena"
        cwd: $case.cwd
        args: $case.expected_args
      }
    ] $case.name
  }
}
