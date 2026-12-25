# shellcheck shell=bash
# shellcheck disable=SC2034
# Sourced from the repository root. Sourcers use `parts`, `config_paths`,
# `betterleaks_scan` and `failed`.

parts=(config repo)
config_paths=(dotfiles nix tests flake.nix flake.lock)

# stdlib regex: re2 wants a writable cache directory, which the agent sandbox lacks.
betterleaks_scan=(--redact --verbose --no-color --no-banner --log-level warn
  --regex-engine stdlib)

failed=0
run() {
  "$@" >&2 || failed=1
}

fail() {
  echo "$1" >&2
  failed=1
}

need() {
  local tool status=0
  for tool; do
    if ! command -v "$tool" >/dev/null; then
      fail "$tool is not on PATH: run this with just"
      status=1
    fi
  done
  return "$status"
}

# Drop the echoed source lines: they may hold secrets and reach agents.
diff_check() {
  local out status=0
  out=$(git diff --check "$@") || status=$?
  out=$(grep -E '^[^-+[:space:]].*:[0-9]+: ' <<<"$out" || true)
  if [[ -n $out ]]; then
    printf '%s\n' "$out" >&2
    return 1
  fi
  # With --no-index, 1 only says that the files differ.
  if ((status > 1)); then
    echo "git diff --check $* failed with status $status" >&2
    return 1
  fi
}

merge_base() {
  git merge-base HEAD origin/main 2>/dev/null || git rev-parse HEAD
}

changed_files() {
  git diff "$(merge_base)" --name-only
  git ls-files --others --exclude-standard
}

usage() {
  echo "Usage: $1" >&2
  exit 64
}
