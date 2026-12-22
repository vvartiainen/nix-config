{ pkgs }:
let
  version = "50.0.0";
  rulesync = pkgs.fetchurl {
    url = "https://github.com/dyoshikawa/rulesync/releases/download/v${version}/rulesync-darwin-arm64";
    executable = true;
    recursiveHash = true;
    hash = "sha256-PJquw5GLjLF2AU2Qcit9TNff3q4hE3hYoTc3aKEjoU8=";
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

    # shellcheck disable=SC2016 # The literal text to look for.
    if jq -e '[.hooks[]?[]?.hooks[]?.command? // empty] | any(contains("''${"))' \
      .claude/settings.json >/dev/null; then
      echo 'Rulesync breaks "''${" for OpenCode, whose hook then fails silently. Use $VAR.' >&2
      exit 1
    fi

    # Copilot runs .claude/settings.json itself, so it needs no file. A
    # hand-written Pi extension also gives the agent feedback on edits, which
    # Rulesync's does not, and hooks from both would run twice.
    targets=opencode,codexcli,antigravity-ide,antigravity-cli
    if [[ ! -e .pi/extensions/repo-checks.ts ]]; then
      targets+=,pi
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
      --targets "$targets" \
      --output-roots "$project" "$@"
  '';
}
