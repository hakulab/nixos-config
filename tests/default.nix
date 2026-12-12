# ==================================================================================================
# Checks
# ==================================================================================================

{
  pkgs,
  inputs,
  repoLib,
}:

{
  nu-command = import ./nu-command { inherit pkgs repoLib; };
  sops = import ./sops { inherit pkgs; };
  scripts = import ./scripts {
    inherit pkgs inputs repoLib;
    root = ../.;
  };
}
