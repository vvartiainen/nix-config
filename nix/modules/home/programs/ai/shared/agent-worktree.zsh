# Allocate the checkout before the client loads its workspace permissions.
agent-worktree() (
  if (( ! $# )); then
    print -u2 'Usage: agent-worktree <command> [args...]'
    return 2
  fi

  local root checkout
  git rev-parse --show-toplevel >/dev/null || return
  root=${XDG_STATE_HOME:-$HOME/.local/state}/nix-config/worktrees
  mkdir -p -- "$root" || return
  checkout=$(mktemp -d "$root/agent.XXXXXX") || return
  if ! git worktree add --detach "$checkout" HEAD >&2; then
    rmdir -- "$checkout"
    return 1
  fi

  print -u2 -- "Worktree: $checkout"
  cd -- "$checkout" || return
  "$@"
)
