# ==================================================================================================
# Dev Shells
# ==================================================================================================

{
  pkgs,
  inputs,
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

    NU_LIB_DIRS = "${dk.nuLib}";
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
