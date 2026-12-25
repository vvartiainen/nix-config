{ pkgs, ... }:
let
  agentsview = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "agentsview";
    version = "0.46.1";
    src = pkgs.fetchurl {
      url = "https://github.com/kenn-io/agentsview/releases/download/v${finalAttrs.version}/agentsview_${finalAttrs.version}_darwin_arm64.tar.gz";
      hash = "sha256-g82Ycqz1v1nnfBSVBEMeMX7tdFNxaaJ/SNcy22+UFBU=";
    };
    sourceRoot = ".";
    nativeBuildInputs = [ pkgs.makeWrapper ];
    dontStrip = true;
    installPhase = ''
      install -Dm755 agentsview $out/libexec/agentsview
      makeWrapper $out/libexec/agentsview $out/bin/agentsview \
        --set AGENTSVIEW_TELEMETRY_ENABLED 0 \
        --set DO_NOT_TRACK 1 \
        --set AGENTSVIEW_DISABLE_UPDATE_CHECK 1
    '';
    meta.mainProgram = "agentsview";
  });
in
{
  home.packages = [ agentsview ];
}
