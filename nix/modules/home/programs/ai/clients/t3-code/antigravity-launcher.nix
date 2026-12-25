# T3's own profile bypasses the global hooks and permissions, so add them there.
# T3 accepts a custom path only when the file is named `agy`.
{
  lib,
  pkgs,
  config,
  repoRoot,
}:
let
  permissions = import ../../permissions {
    inherit
      lib
      config
      repoRoot
      ;
  };
  settings = import ../antigravity/settings.nix {
    inherit
      lib
      pkgs
      config
      repoRoot
      ;
  };
  managed = (pkgs.formats.json { }).generate "antigravity-profile-settings.json" settings.sandbox;
  hooks = "${config.home.homeDirectory}/.gemini/config/hooks.json";
  sandboxExports = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      name: value: "export ${name}=${lib.escapeShellArg value}"
    ) permissions.sandboxEnv
  );
in
pkgs.writeShellScriptBin "agy" ''
  set -euo pipefail
  if [[ "''${1-}" == acp ]]; then
    gemini_dir= app_dir=
    args=("$@")
    for ((i = 1; i < ''${#args[@]}; i++)); do
      case "''${args[i]}" in
        --gemini-dir) gemini_dir=''${args[i + 1]-} ;;
        --gemini-dir=*) gemini_dir=''${args[i]#*=} ;;
        --app-data-dir) app_dir=''${args[i + 1]-} ;;
        --app-data-dir=*) app_dir=''${args[i]#*=} ;;
      esac
    done
    if [[ -n "$gemini_dir" ]]; then
      ${pkgs.coreutils}/bin/mkdir -p "$gemini_dir/config"
      ${pkgs.coreutils}/bin/ln -sfn ${lib.escapeShellArg hooks} "$gemini_dir/config/hooks.json"
      if [[ -n "$app_dir" ]]; then
        [[ "$app_dir" == /* ]] || app_dir="$gemini_dir/$app_dir"
        file="$app_dir/settings.json"
        current=/dev/null
        [[ -f "$file" ]] && current="$file"
        ${pkgs.coreutils}/bin/mkdir -p "$app_dir"
        temporary=$(${pkgs.coreutils}/bin/mktemp "$file.XXXXXX")
        trap '${pkgs.coreutils}/bin/rm -f "$temporary"' EXIT
        ${pkgs.jq}/bin/jq -n --slurpfile managed ${managed} \
          '([inputs] | .[0] // {}) * $managed[0]' "$current" > "$temporary"
        ${pkgs.coreutils}/bin/chmod 600 "$temporary"
        ${pkgs.coreutils}/bin/mv "$temporary" "$file"
        trap - EXIT
      fi
    fi
  fi
  ${sandboxExports}
  exec /opt/homebrew/bin/agy "$@"
''
