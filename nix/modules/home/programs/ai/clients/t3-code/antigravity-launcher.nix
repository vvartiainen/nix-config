# T3 Code runs `agy acp --gemini-dir PROFILE --app-data-dir DIR` with its own
# profile under its state directory, so the global hooks.json and the CLI's
# permission settings do not reach those sessions. T3 itself links
# ~/.gemini/{AGENTS.md,config/mcp_config.json} into the profile and writes
# its sign-in settings to PROFILE/DIR/settings.json before each launch.
# This launcher adds the managed hooks and sandbox permissions there, then
# runs the Homebrew CLI. T3 accepts a custom path only when the file is named
# `agy`. The mode stays T3's: it sets the ACP session mode per runtime mode.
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
        # Keep T3's keys; the managed keys win.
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
