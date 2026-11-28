# shellcheck shell=bash
set -e

case ${1:-} in
  -h | --help)
    printf '%s\n' 'Usage: codex-worktree [--existing] [codex arguments...]' \
      'Create a detached worktree from HEAD, or use the current linked worktree with --existing.'
    exit 0
    ;;
  --existing)
    shift
    ;;
  *)
    git rev-parse --show-toplevel >/dev/null
    worktrees="${XDG_STATE_HOME:-$HOME/.local/state}/nix-config/worktrees"
    mkdir -p -- "$worktrees"
    checkout=$(mktemp -d "$worktrees/codex.XXXXXX")
    if ! git worktree add --detach "$checkout" HEAD >&2; then
      rmdir -- "$checkout" 2>/dev/null || true
      exit 1
    fi
    printf 'Worktree: %s\n' "$checkout" >&2
    cd -- "$checkout"
    ;;
esac

git_dir=$(git rev-parse --absolute-git-dir)
common_dir=$(git rev-parse --path-format=absolute --git-common-dir)
if [[ $git_dir == "$common_dir" ]]; then
  printf '%s\n' 'codex-worktree --existing requires a linked Git worktree.' >&2
  exit 1
fi

# Codex protects the resolved .git pointer target unless it has its own write entry.
exec codex --add-dir "$git_dir" --add-dir "$common_dir" "$@"
