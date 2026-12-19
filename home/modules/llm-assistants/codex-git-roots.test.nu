#!/usr/bin/env nu

# ==================================================================================================
# Codex Git Writable Roots Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "codex-git-roots.nu")

def --env linked-checkout [] {
  cd ($env.TMPDIR | path expand --strict)
  let common = ($env.PWD | path join "main repo/.git")
  let private = ($common | path join "worktrees/branch")
  mkdir $private ($common | path join "objects") ($common | path join "refs/heads")
  mkdir ($common | path join "logs/refs/heads") "branch"
  cd "branch"

  $"gitdir: ($private)\n" | save ".git"
  $"($env.PWD)/.git\n" | save ($private | path join "gitdir")
  "../..\n" | save ($private | path join "commondir")
  "ref: refs/heads/branch\n" | save ($private | path join "HEAD")
  $common
}

def assert-commit-roots [common: path] {
  let run = (run-script $SCRIPT)
  assert equal $run.exit_code 0 $run.stderr
  assert equal ($run.stdout | from json) [
    ($common | path join "worktrees/branch")
    ($common | path join "objects")
    ($common | path join "refs/heads")
    ($common | path join "logs/refs/heads")
    ($common | path join "packed-refs.lock")
  ]
}

def "test linked checkout allows just the metadata needed for a commit" [] {
  let common = (linked-checkout)
  assert-commit-roots $common
}

def "test relative pointers resolve from each end of the worktree link" [] {
  let common = (linked-checkout)
  "gitdir: ../main repo/.git/worktrees/branch\n" | save --force ".git"
  "../../../../branch/.git\n" | save --force ($common | path join "worktrees/branch/gitdir")
  assert-commit-roots $common
}

def "test unmatched worktree pointer grants no writes" [] {
  let common = (linked-checkout)
  rm ($common | path join "worktrees/branch/gitdir")
  let run = (run-script $SCRIPT)
  assert equal $run.exit_code 0 $run.stderr
  assert equal $run.stdout ""
}

def "test redirected object store grants no writes" [] {
  let common = (linked-checkout)
  let objects = ($common | path join "objects")
  let elsewhere = ($env.PWD | path dirname | path join "elsewhere")
  mv $objects $elsewhere
  ^ln -s $elsewhere $objects
  let run = (run-script $SCRIPT)
  assert equal $run.exit_code 0 $run.stderr
  assert equal $run.stdout ""
}
