{ pkgs }:
let
  version = "49.0.0";
  rulesync = pkgs.fetchurl {
    url = "https://github.com/dyoshikawa/rulesync/releases/download/v${version}/rulesync-darwin-arm64";
    executable = true;
    recursiveHash = true;
    hash = "sha256-6G1XovQQgrIoLuByB+eJ1+tetr2V9+JeEoGw96QAnpo=";
  };
in
pkgs.writeShellApplication {
  name = "convert-claude-hooks";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.jq
  ];
  text = ''
    usage="Usage: convert-claude-hooks [--dry-run] (run in the project root)"
    case "$*" in
      -h|--help) echo "$usage"; exit 0 ;;
      ""|--dry-run) ;;
      *) echo "$usage" >&2; exit 2 ;;
    esac

    project=$(pwd -P)
    if [[ ! -f .claude/settings.json ]]; then
      echo "Missing .claude/settings.json in $project" >&2
      exit 1
    fi

    # Rulesync splits --output-roots on commas.
    if [[ "$project" == *,* ]]; then
      echo "Rulesync cannot handle commas in the project path" >&2
      exit 1
    fi

    # Isolate the import from any Rulesync sources or config in the project.
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    cd "$work"
    ${rulesync} import --targets claudecode --features hooks --output-root "$project"
    if ! jq -e '.hooks | any(.[]?; length > 0)' .rulesync/hooks.jsonc >/dev/null; then
      echo "No Claude hooks were imported" >&2
      exit 1
    fi
    ${rulesync} generate --features hooks \
      --targets pi,opencode,codexcli,antigravity-ide,antigravity-cli \
      --output-roots "$project" "$@"
  '';
}
