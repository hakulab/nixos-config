#!/usr/bin/env nu

# ==================================================================================================
# HTTP Liveness Heartbeat Reporter
# ==================================================================================================

# Probe a local HTTP health endpoint and ping a Better Stack heartbeat URL on success.
def main [
  --health-url: string # Local HTTP health endpoint to probe
  --url-file: path # Path to the file containing the heartbeat URL
] {
  let url = (open --raw $url_file | decode utf-8 | str trim)
  if ($url | is-empty) {
    error make { msg: $"heartbeat URL file is empty: ($url_file)" }
  }

  (
    ^curl $health_url
      -fsSL
      --connect-timeout 5
      --max-time 10
      --output "/dev/null"
  )

  (
    $'url = "($url)"(char nl)'
    | ^curl
      -fsSL
      --connect-timeout 5
      --max-time 15
      --output "/dev/null"
      --config "-"
  )
}
