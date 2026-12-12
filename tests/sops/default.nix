# ==================================================================================================
# SOPS Recipient Checks
# ==================================================================================================

{ pkgs }:

pkgs.runCommand "sops-recipient-check" { nativeBuildInputs = [ pkgs.nushell ]; } ''
  nu --no-config-file ${./test.nu} ${../../.sops.yaml} ${../../secrets}
  touch "$out"
''
