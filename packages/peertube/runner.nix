# ==================================================================================================
# PeerTube Runner (slim build)
# ==================================================================================================

{
  pkgs,
}:

pkgs.peertube.overrideAttrs (old: {
  pname = "peertube-runner";
  outputs = [ "out" ];

  # Pin to upstream's pnpm fetch, since the `pname` rename would otherwise re-derive it via
  # `finalAttrs.pname` and trigger an identical-content refetch.
  inherit (pkgs.peertube) pnpmDeps;

  buildPhase = ''
    runHook preBuild

    export HOME=$PWD

    # Upstream's `packages/server-commands/tsconfig.json` omits `../node-utils` from `references`,
    # so `tsc -b` in `build:peertube-runner` fails to resolve `@peertube/peertube-node-utils` unless
    # `packages/node-utils` is built first (upstream's full build masks this via `build:server`).
    npm run tsc -- -b packages/node-utils/tsconfig.json
    npm run build:peertube-runner
    patchShebangs apps/peertube-runner/dist/peertube-runner.mjs

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/bin" "$out/lib/peertube-runner"
    cp apps/peertube-runner/dist/peertube-runner.mjs apps/peertube-runner/package.json \
      "$out/lib/peertube-runner/"
    ln -s "$out/lib/peertube-runner/peertube-runner.mjs" "$out/bin/peertube-runner"

    runHook postInstall
  '';

  meta = old.meta // {
    description = "PeerTube remote runner (slim build, bundled JS only)";
    mainProgram = "peertube-runner";
  };
})
