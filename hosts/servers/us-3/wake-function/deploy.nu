#!/usr/bin/env nu

# ==================================================================================================
# US-3 Wake Function Deploy
# ==================================================================================================

# Deploy the us-3 wake Cloud Run Function using env.yaml and Secret Manager bindings.
def main [] {
  let dir = $env.FILE_PWD
  let env_file = ($dir | path join "env.yaml")
  let args = [
    "functions"
    "deploy"
    "us-3-wake"
    "--gen2"
    "--runtime=nodejs26"
    "--region=us-west1"
    "--entry-point=wake"
    "--trigger-http"
    "--allow-unauthenticated"
    "--service-account=us-3-wake@hakula-infra.iam.gserviceaccount.com"
    $"--env-vars-file=($env_file)"
    "--set-secrets=GITHUB_WEBHOOK_SECRET=github-webhook-secret:latest"
    $"--source=($dir)"
    "--project=hakula-infra"
  ]

  if (which gcloud | is-not-empty) {
    ^gcloud ...$args
  } else {
    ^nix shell "nixpkgs#google-cloud-sdk" -c gcloud ...$args
  }
}
