{
  lib,
  pkgs,
  userName,
  ...
}:
let
  # Keep byte-identical (no strip or shebang patching): ad-hoc signed binaries run unquarantined.
  airplayPlugin = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "iina-airplay";
    version = "0.4.2";

    src = pkgs.fetchurl {
      url = "https://github.com/ozykhan/iina-airplay/releases/download/v${finalAttrs.version}/iina-airplay.iinaplgz";
      hash = "sha256-83qR8NJ6mdEX6qcotUuTM2JlS9MlZ7gLweb6YYfeiUo=";
    };

    nativeBuildInputs = [ pkgs.unzip ];
    dontBuild = true;
    dontFixup = true;

    unpackPhase = ''
      runHook preUnpack
      unzip -q "$src" -d plugin
      runHook postUnpack
    '';

    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -R plugin/. "$out/"
      runHook postInstall
    '';

    meta = {
      description = "IINA plugin that casts the current file to an AirPlay device";
      homepage = "https://github.com/ozykhan/iina-airplay";
      license = lib.licenses.mit;
      platforms = [ "aarch64-darwin" ];
      sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    };
  });
in
{
  environment.systemPackages = [ pkgs.iina ];

  system.defaults.CustomUserPreferences."com.colliderli.iina".SUEnableAutomaticChecks = false;

  home-manager.users.${userName} = { lib, ... }: {
    # Copied, not linked, so IINA can write plugin data.
    home.activation.iinaAirPlayPlugin = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      plugins="$HOME/Library/Application Support/com.colliderli.iina/plugins"
      plugin="$plugins/dev.faruk.iina-airplay.iinaplugin"
      if ! /usr/bin/grep -q "\"version\": \"${airplayPlugin.version}\"" "$plugin/Info.json" 2>/dev/null; then
        run mkdir -p "$plugins"
        run rm -rf "$plugin"
        run cp -R ${lib.escapeShellArg "${airplayPlugin}/."} "$plugin"
      fi
    '';
  };
}
