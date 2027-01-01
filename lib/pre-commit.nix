# ==================================================================================================
# Pre-commit Hooks
# ==================================================================================================

{
  pkgs,
  inputs,
  repoLib,
}:

let
  dk = inputs.devkit.lib.mkLib pkgs;
in
dk.preCommit {
  src = inputs.self;

  hooks = {
    doctoc.enable = true;
    end-of-file-fixer.excludes = [ "^secrets/" ];
    markdownlint-cli2.settings.configPath = "";
    nu-check = {
      enable = true;
      settings.libDirs = [
        dk.nuLib
        repoLib.nuLib
      ];
    };
    prettier = {
      enable = true;
      excludes = [ "^secrets/" ];
    };
    shellcheck.enable = true;
    shfmt.enable = true;
    taplo.enable = true;
    trim-trailing-whitespace.excludes = [
      "^secrets/"
      "\\.patch$"
    ];
  };
}
