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

const COLMENA_CFG = {mode: "colmena"}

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

  let cases = [
    [name cwd argv overlay home expected_cwd expected_args expected_stderr];
    ["no-overlay" $root [--dry -- --show-trace] null null $root [darwin switch ".#macbook" --dry -- --show-trace] ""]
    ["blank-overlay" $root [--dry] "  \n\t " null $root [darwin switch ".#macbook" --dry] ""]
    ["inside-symlink" $overlay_link [--dry] $"($overlay)\n" null $overlay [darwin switch ".#macbook" --dry] ""]
    ["from-checkout" $checkout [--dry -- --show-trace] $"($overlay)\n" null $checkout [darwin switch --override-input nixos-config $"path:($checkout)" $"($overlay)#macbook" --dry -- --show-trace] $"Using overlay flake: ($overlay)\n"]
    ["from-other-repo" $other_repo [--ask] $overlay null $other_repo [darwin switch $"($overlay)#macbook" --ask] $"Using overlay flake: ($overlay)\n"]
    ["from-overlay-wt" $overlay_wt [] $overlay null $overlay_wt [darwin switch $"($overlay)#macbook"] $"Using overlay flake: ($overlay)\n"]
    ["without-input" $checkout [] $plain_overlay null $checkout [darwin switch $"($plain_overlay)#macbook"] $"Using overlay flake: ($plain_overlay)\n"]
    ["tilde-overlay" $other_repo [] "~/overlay\n" $root $other_repo [darwin switch $"($overlay)#macbook"] $"Using overlay flake: ($overlay)\n"]
  ]

  for case in $cases {
    let result = (run-deploy $DARWIN_CFG $case.cwd $case.argv --overlay $case.overlay --home $case.home)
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
    [argv nh_exit expected_calls];
    [[] 0 [{command: "nh", cwd: $root, args: [os switch ".#wsl"]} {command: "post-switch-hook", args: []}]]
    [["--help"] 0 [{command: "nh", cwd: $root, args: [os switch ".#wsl" --help]}]]
    [["-h"] 0 [{command: "nh", cwd: $root, args: [os switch ".#wsl" -h]}]]
    [["--dry"] 0 [{command: "nh", cwd: $root, args: [os switch ".#wsl" --dry]}]]
    [["-n"] 0 [{command: "nh", cwd: $root, args: [os switch ".#wsl" -n]}]]
    [[] 42 [{command: "nh", cwd: $root, args: [os switch ".#wsl"]}]]
  ]

  for case in $cases {
    let result = (run-deploy $LINUX_CFG $root $case.argv --nh-exit $case.nh_exit)
    assert equal $result.run.exit_code $case.nh_exit
    assert equal $result.calls $case.expected_calls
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
    [name cwd argv overlay expected_args expected_stderr];
    ["no-overlay" $root [--on us-4] null [apply --on us-4] ""]
    ["in-overlay" $overlay [--on us-4] $overlay [apply --on us-4] ""]
    ["from-checkout" $checkout [--on us-4] $overlay [apply -f $overlay_flake --on us-4] $"($notice)($locked_note)"]
    ["from-other" $other [--on "@cloudcone"] $overlay [apply -f $overlay_flake --on "@cloudcone"] $notice]
    ["explicit-short" $root [-f ./custom/flake.nix] $overlay [apply -f ./custom/flake.nix] ""]
    ["explicit-attached" $root [-f./custom/flake.nix] $overlay [apply -f./custom/flake.nix] ""]
    ["explicit-long" $root [--config=./custom/flake.nix] $overlay [apply --config=./custom/flake.nix] ""]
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
