# shellcheck shell=bash
# The scripts that source this read `parts`, `config_paths`,
# `betterleaks_scan` and `failed`.
# shellcheck disable=SC2034
#
# Sourced by the tier scripts lint.sh and unit.sh, by check.sh and by the
# pre-commit recipe, from the repository root.
#
# A tier script takes targets: a part of the repository or, for lint, a file.
# Without one it takes every part. It runs everything it selected and then
# exits non-zero if anything failed, so one run shows every failure.
# Diagnostics go to stderr.
#
# The part `config` is the configuration this repository deploys and its
# tests: the paths in config_paths. The part `repo` is everything else: the
# tooling, the documentation and repository-wide checks.

parts=(config repo)
config_paths=(dotfiles nix tests flake.nix flake.lock)

# betterleaks needs the stdlib regex engine in the agent sandbox; re2 wants a
# writable cache directory. --verbose names the file and line of a finding,
# --redact keeps the secret out of the output.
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

# A missing tool fails the check: a skipped one would look clean.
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

# git diff --check with the given arguments. Git echoes each offending source
# line after its diagnostic; that line may hold a secret and the hooks send
# this output to an agent, so only the `file:line: problem` lines are kept.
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

# Where the branch left main, so work an agent committed is still checked.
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
