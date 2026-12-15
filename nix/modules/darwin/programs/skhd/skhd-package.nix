{
  lib,
  stdenv,
  fetchurl,
  zig_0_17,
  apple-sdk,
  writeShellScriptBin,
  versionCheckHook,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "skhd-zig";
  version = "0.2.4";

  src = fetchurl {
    url = "https://github.com/jackielii/skhd.zig/archive/refs/tags/v${finalAttrs.version}.tar.gz";
    hash = "sha256-dAKWDumL5XJylObmTBqhjK8Nbb6v52nRxtpRfzfl+Ts=";
  };

  # Reset visual mode state on startup/reload without a launchd shell wrapper.
  patches = [ ../../../../../patches/skhd-default-mode.patch ];

  zigDeps = zig_0_17.fetchDeps {
    inherit (finalAttrs) pname version src;
    hash = "sha256-7OmEKGbMmtUaxgsY0IDHC7yUQWY1umMEmVhg/KWGvUc=";
  };

  nativeBuildInputs = [
    zig_0_17.hook
    (writeShellScriptBin "xcrun" ''
      echo "${apple-sdk.sdkroot}"
    '')
  ];

  postConfigure = ''
    cp -rL ${finalAttrs.zigDeps} "$ZIG_GLOBAL_CACHE_DIR/p"
    chmod -R u+w "$ZIG_GLOBAL_CACHE_DIR/p"
  '';

  postInstall = ''
    bash scripts/make-app.sh "$out/bin/skhd" "$out/Applications/skhd.app"
  '';

  doCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  meta = {
    description = "Simple hotkey daemon for macOS, ported to Zig";
    homepage = "https://github.com/jackielii/skhd.zig";
    license = lib.licenses.mit;
    mainProgram = "skhd";
    platforms = lib.platforms.darwin;
  };
})
