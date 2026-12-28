#!/usr/bin/env nu

# ==================================================================================================
# Feishu CLI Configuration Activation
# ==================================================================================================

use config-file.nu [save-atomic]

# Render ~/.lark-cli/config.json from decrypted SOPS secrets when no config exists yet.
def main [
  --app-id-file: path # Path to the decrypted Feishu app ID
  --app-secret-file: path # Path to the decrypted Feishu app secret
  --output-file: path # Path to the generated lark-cli config file
] {
  if (
    ($output_file | path exists)
    or (not ($app_id_file | path exists))
    or (not ($app_secret_file | path exists))
  ) {
    return
  }

  let app_id = try { open --raw $app_id_file | into string | str trim } catch { "" }
  if ($app_id | is-empty) {
    return
  }

  let config = {
    strictMode: "user"
    apps: [
      {
        appId: $app_id
        appSecret: {
          source: "file"
          id: ($app_secret_file | into string)
        }
        brand: "feishu"
        defaultAs: "user"
        strictMode: "user"
      }
    ]
  }

  ^install -dm0700 ($output_file | path dirname)
  save-atomic $"($config | to json --indent 2)\n" $output_file --mode "0600"
}
