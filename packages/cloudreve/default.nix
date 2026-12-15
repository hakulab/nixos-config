# ==================================================================================================
# Cloudreve (Self-hosted Cloud Storage)
# ==================================================================================================

{
  pkgs,
  lib,
}:

let
  version = "4.20.0";
  baseUrl = "https://github.com/cloudreve/cloudreve/releases/download/${version}";

  sources = {
    x86_64-linux = {
      url = "${baseUrl}/cloudreve_${version}_linux_amd64.tar.gz";
      hash = "sha256-FiSU70oPOI0uiGhKl8wpENSq7uVAruEsQdqhC2j23WQ=";
    };
  };

  platform = pkgs.stdenv.hostPlatform.system;
  source = sources.${platform} or (throw "Unsupported platform: ${platform}");
in
pkgs.stdenv.mkDerivation {
  pname = "cloudreve";
  inherit version;

  src = pkgs.fetchurl {
    inherit (source) url hash;
  };

  sourceRoot = ".";

  nativeBuildInputs = [
    pkgs.autoPatchelfHook
  ];
  buildInputs = [
    pkgs.stdenv.cc.cc.lib
  ];

  installPhase = ''
    runHook preInstall
    install -Dm0755 cloudreve "$out/bin/cloudreve"
    runHook postInstall
  '';

  meta = {
    description = "Self-hosted file management and sharing system";
    homepage = "https://cloudreve.org";
    license = lib.licenses.gpl3Plus;
    platforms = builtins.attrNames sources;
    mainProgram = "cloudreve";
  };
}
