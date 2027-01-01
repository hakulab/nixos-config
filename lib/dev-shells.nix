# ==================================================================================================
# Dev Shells
# ==================================================================================================

{
  pkgs,
  inputs,
  repoLib,
  preCommit,
}:

let
  dk = inputs.devkit.lib.mkLib pkgs;

  tooling = import ./tooling.nix {
    inherit pkgs;
  };

  basePackages = preCommit.nativeBuildInputs ++ tooling.all;
in
{
  default = pkgs.mkShell {
    packages = tooling.all;

    inputsFrom = [ preCommit ];

    shellHook = ''
      if repo_root=$(git rev-parse --show-toplevel 2>/dev/null) && [ -d "$repo_root/lib/nu" ]; then
        export NU_LIB_DIRS="${dk.nuLib}:$repo_root/lib/nu"
      else
        export NU_LIB_DIRS="${dk.nuLib}:${repoLib.nuLib}"
      fi
    '';
  };

  browser = pkgs.mkShell {
    packages = [
      pkgs.browser-tools
      pkgs.nodejs_26
      (pkgs.unstable.python3.withPackages (ps: [
        ps.playwright
      ]))
    ]
    ++ basePackages;

    PLAYWRIGHT_BROWSERS_PATH = pkgs.browser-tools.browsers;
  };
}
