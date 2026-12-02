#!/usr/bin/env bash
# Print the checkouts beside a T3 thread workspace that belong to other
# repositories. T3 gives a multi-repository thread one worktree per tracked
# folder under the thread root, so a session started in one repository sees
# the others as siblings.
#
# `claude` is launched with these as extra directories. Claude then grants
# sandboxed Git writes to a worktree it "was started in or [was] given", which
# includes an added worktree but not a sibling reached with `cd`. Without the
# grant, a commit in a sibling fails with
#   unable to create '<main>/.git/worktrees/<name>/index.lock'
# and needs an approved retry outside the sandbox.
#
# Only linked worktrees of a different repository are printed: worktrees of
# the session's own repository are other threads' checkouts, and stay alone.
set -euo pipefail

workspace=${1:-$PWD}
root=$(dirname "$workspace")

# Only inside a T3 thread root, which is <...>/<project>/t3-<id>/<checkout>.
case ${root##*/} in
  t3-*) ;;
  *) exit 0 ;;
esac

# Read a linked worktree's shared Git directory from its pointer file. Printing
# nothing means the checkout is not a linked worktree.
shared_git_dir() {
  local pointer=$1/.git target
  [[ -f $pointer ]] || return 0
  target=$(sed -n 's/^gitdir: *//p' "$pointer" | head -n 1)
  [[ -n $target ]] || return 0
  [[ ${target%/} != "$target" ]] && target=${target%/}
  [[ $(basename "$(dirname "$target")") == worktrees ]] || return 0
  dirname "$(dirname "$target")"
}

own=$(shared_git_dir "$workspace")
for checkout in "$root"/*/; do
  checkout=${checkout%/}
  [[ -d $checkout ]] || continue
  shared=$(shared_git_dir "$checkout")
  [[ -n $shared ]] || continue
  [[ $shared == "$own" ]] && continue
  printf '%s\n' "$checkout"
done
