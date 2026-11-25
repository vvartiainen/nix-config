{ lib, pkgs, ... }:
let
  sfSymbols = pkgs.stdenvNoCC.mkDerivation {
    pname = "sf-symbols";
    version = "27.2";

    # Apple publishes successive versions at the same disk image URL.
    src = pkgs.fetchurl {
      url = "https://devimages-cdn.apple.com/design/resources/download/SF-Symbols-27.dmg";
      hash = "sha256-vPkA+e+pb2HD1HD998ttWoC0m/ZF2kSRnrnBg18CBG8=";
    };

    nativeBuildInputs = [
      pkgs._7zz
      pkgs.xar
      pkgs.cpio
      pkgs.makeWrapper
    ];

    unpackPhase = ''
      runHook preUnpack

      7zz x "$src" -odisk -bso0
      xar -xf disk/SFSymbols.pkg SFSymbolsPackage.pkg/Payload
      mkdir payload
      cd payload
      gzip -dc ../SFSymbolsPackage.pkg/Payload | cpio -idm

      runHook postUnpack
    '';

    dontBuild = true;
    # Preserve Apple's signatures on the app, frameworks and CLI.
    dontFixup = true;

    installPhase = ''
      runHook preInstall

      app="$out/Applications/SF Symbols.app"
      mkdir -p "$out/Applications" "$out/bin" "$out/share"
      mv "Applications/SF Symbols.app" "$app"
      mv Library/Fonts "$out/share/fonts"
      makeWrapper "$app/Contents/Executables/sfsymbols" "$out/bin/sfsymbols"

      runHook postInstall
    '';

    meta = {
      description = "Apple's browser and design tool for SF Symbols";
      homepage = "https://developer.apple.com/sf-symbols/";
      license = lib.licenses.unfree;
      platforms = lib.platforms.darwin;
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      mainProgram = "sfsymbols";
    };
  };
in
{
  environment.systemPackages = [ sfSymbols ];
  fonts.packages = [ "${sfSymbols}/share/fonts" ];
}
