# ==================================================================================================
# Lark CLI
# ==================================================================================================

{
  pkgs,
  lib,
  proxyHost ? null,
}:

let
  version = "1.0.102";
in
pkgs.buildGoModule {
  pname = "lark-cli";
  inherit version;

  src = pkgs.fetchFromGitHub {
    owner = "larksuite";
    repo = "cli";
    tag = "v${version}";
    hash = "sha256-jad6xw7am8Ouommn9sN35kpasl03ZyGYXRmnqJE4K8M=";
  };

  vendorHash = "sha256-6VdUihUOhGH9zjLundtjj7TWVsKU4rvNVJZXL6R7YTU=";

  subPackages = [ "." ];

  ldflags = [
    "-s"
    "-w"
    "-X github.com/larksuite/cli/internal/build.Version=${version}"
  ];

  postPatch = lib.optionalString (proxyHost != null) ''
    substituteInPlace internal/core/types.go \
      --replace-fail "open.feishu.cn" "${proxyHost}" \
      --replace-fail "accounts.feishu.cn" "${proxyHost}" \
      --replace-fail "mcp.feishu.cn" "${proxyHost}"
  '';

  # Proxy host rewriting invalidates upstream endpoint assertions.
  doCheck = proxyHost == null;

  postInstall = ''
    mv "$out/bin/cli" "$out/bin/lark-cli"
  '';

  meta = {
    description = "Official Lark / Feishu CLI";
    homepage = "https://github.com/larksuite/cli";
    license = lib.licenses.mit;
    mainProgram = "lark-cli";
  };
}
