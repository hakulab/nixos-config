# ==================================================================================================
# Rclone Helpers
# ==================================================================================================

{
  lib,
}:

{
  mkGdriveEnv =
    {
      clientIdPlaceholder,
      clientSecretPlaceholder,
      tokenPlaceholder,
      remote ? "gdrive",
      scope ? "drive.file",
    }:
    let
      remoteVar = lib.toUpper (lib.replaceStrings [ "-" ] [ "_" ] remote);
    in
    ''
      RCLONE_CONFIG=/dev/null
      RCLONE_CONFIG_${remoteVar}_TYPE=drive
      RCLONE_CONFIG_${remoteVar}_SCOPE=${scope}
      RCLONE_CONFIG_${remoteVar}_CLIENT_ID=${clientIdPlaceholder}
      RCLONE_CONFIG_${remoteVar}_CLIENT_SECRET=${clientSecretPlaceholder}
      RCLONE_CONFIG_${remoteVar}_TOKEN='${tokenPlaceholder}'
    '';
}
