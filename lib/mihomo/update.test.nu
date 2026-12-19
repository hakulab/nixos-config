#!/usr/bin/env nu

# ==================================================================================================
# Mihomo Update Tests
# ==================================================================================================

use std/assert
use test-runner.testlib.nu [run-script]

const SCRIPT_DIR = path self "."
const SCRIPT = ($SCRIPT_DIR | path join "update.nu")
const SUBSCRIPTION = ($SCRIPT_DIR | path join "fixtures/update/subscription/config.yaml")

const PREVIOUS = "log-level: info\n"
const SECRET = "test-secret"
const SUBSCRIPTION_URL = "https://sub.example.com/x"
const BASE_TUN = {
  enable: false
  stack: "gvisor"
}
const PREPEND_PROXY = {
  name: "LocalSocks"
  type: "socks5"
  server: "127.0.0.1"
  port: 1055
}
const PREPEND_RULE_PROVIDERS = {
  LocalBypass: {
    type: "inline"
    behavior: "classical"
    payload: ["DOMAIN-SUFFIX,internal.example"]
  }
}
const PREPEND_RULE = "RULE-SET,LocalBypass,DIRECT"

def setup-env [previous: bool]: nothing -> record {
  let dir = (mktemp -d)
  let config_dir = ($dir | path join "mihomo")
  let secret_file = ($dir | path join "secret")
  let url_file = ($dir | path join "subscription-url")
  let config_file = ($dir | path join "update.json")
  let target = ($config_dir | path join "config.yaml")
  let marker = ($config_dir | path join ".updated")

  mkdir $config_dir
  if $previous {
    $PREVIOUS | save $target
  }
  $SECRET | save $secret_file
  $SUBSCRIPTION_URL | save $url_file

  {
    baseConfig: {
      "mixed-port": 7897
      "log-level": "warning"
      "allow-lan": false
      "tun": $BASE_TUN
    }
    configDir: $config_dir
    secretFile: $secret_file
    subscriptionUrlFile: $url_file
    proxyVars: []
    curlArgs: []
    prependProxies: [$PREPEND_PROXY]
    prependRuleProviders: $PREPEND_RULE_PROVIDERS
    prependRules: [$PREPEND_RULE]
  }
  | to json
  | save $config_file

  {
    config_dir: $config_dir
    config_file: $config_file
    target: $target
    marker: $marker
  }
}

def run-update-in [
  env_info: record
  curl_status: int
  body: string
  mihomo_status: int
]: nothing -> record {
  let run = with-env {
    PATH: ($env.PATH | prepend $env.NU_TEST_STUBS)
    STUB_CURL_STATUS: ($curl_status | into string)
    STUB_CURL_BODY: $body
    STUB_MIHOMO_STATUS: ($mihomo_status | into string)
  } {
    run-script $SCRIPT --config $env_info.config_file
  }

  let staging = (
    ls -a $env_info.config_dir
    | get name
    | path basename
    | where {|name| $name | str starts-with ".config.staging." }
  )

  {
    run: $run
    target: $env_info.target
    marker: $env_info.marker
    staging: $staging
  }
}

def run-update [
  curl_status: int
  body: string
  mihomo_status: int
  previous: bool
]: nothing -> record {
  let env_info = (setup-env $previous)
  run-update-in $env_info $curl_status $body $mihomo_status
}

def "test the update stages, validates, and replaces the config" [] {
  let subscription = (open --raw $SUBSCRIPTION)
  let cases = [
    [name curl_status body mihomo_status previous status];
    ["fetch fails" 18 $subscription 0 true 1]
    ["mihomo rejects" 0 $subscription 1 true 1]
    ["success" 0 $subscription 0 true 0]
    ["success without an existing config" 0 $subscription 0 false 0]
  ]

  for case in $cases {
    let result = (run-update $case.curl_status $case.body $case.mihomo_status $case.previous)
    let context = $"($case.name): ($result.run.stderr)"

    assert equal $result.run.exit_code $case.status $context
    assert equal $result.staging [] $"($context): staging file left behind"

    if $case.status != 0 {
      assert equal (open --raw $result.target) $PREVIOUS $"($context): config changed on failure"
      assert not ($result.marker | path exists) $"($context): marker created on failure"
      continue
    }

    let merged = (open $result.target)
    assert equal $merged.mixed-port 7897 $context
    assert equal $merged.allow-lan false $context
    assert equal $merged.tun $BASE_TUN $context
    assert equal $merged.secret $SECRET $context
    assert equal $merged.proxies [
      $PREPEND_PROXY
      {
        name: "SubNode"
        type: "ss"
        server: "1.2.3.4"
        port: 443
      }
    ] $context
    assert equal $merged.rule-providers $PREPEND_RULE_PROVIDERS $context
    assert equal $merged.rules [
      $PREPEND_RULE
      "DOMAIN,sub.example.com,DIRECT"
      "MATCH,DIRECT"
    ] $context
    assert ($result.marker | path exists) $"($context): marker missing after update"

    if $case.previous {
      assert equal (open --raw $"($result.target).bak") $PREVIOUS $context
    } else {
      assert not ($"($result.target).bak" | path exists) $context
    }
  }
}

def "test the update skips backup, write, and marker when config is unchanged" [] {
  let subscription = (open --raw $SUBSCRIPTION)
  let env_info = (setup-env false)
  let first = (run-update-in $env_info 0 $subscription 0)
  assert equal $first.run.exit_code 0 $"initial setup failed: ($first.run.stderr)"
  assert ($env_info.marker | path exists) "initial update should create marker"

  let initial_bytes = (open --raw $env_info.target | into binary)
  let backup_file = $"($env_info.target).bak"
  "old-backup\n" | save $backup_file

  let second = (run-update-in $env_info 0 $subscription 0)
  let context = $"unchanged: ($second.run.stderr)"
  assert equal $second.run.exit_code 0 $context

  assert equal $second.staging [] $"($context): staging file left behind"
  assert ($second.run.stdout | str contains "Mihomo config unchanged, skipping update") $context
  assert equal (open --raw $env_info.target | into binary) $initial_bytes $context
  assert equal (open --raw $backup_file) "old-backup\n" $"($context): backup was overwritten"
  assert not ($env_info.marker | path exists) $"($context): stale marker was not cleared"
}

def "test the update merges prepended rule-providers with subscription providers" [] {
  let sub_provider = {
    type: "inline"
    behavior: "classical"
    payload: ["DOMAIN-SUFFIX,sub.example"]
  }
  let subscription = (
    open $SUBSCRIPTION
    | insert rule-providers {
      LocalBypass: {
        type: "inline"
        behavior: "classical"
        payload: ["DOMAIN-SUFFIX,hijacked.example"]
      }
      SubRules: $sub_provider
    }
    | to yaml
  )
  let result = (run-update 0 $subscription 0 false)
  let context = $"merge rule-providers: ($result.run.stderr)"

  assert equal $result.run.exit_code 0 $context
  let merged = (open $result.target)
  let expected_providers = ($PREPEND_RULE_PROVIDERS | insert SubRules $sub_provider)
  assert equal $merged.rule-providers $expected_providers $context
}
