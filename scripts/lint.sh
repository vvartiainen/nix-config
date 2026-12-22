#!/usr/bin/env bash
# lint.sh [config|repo|FILE]...
# Static checks that run no tests and change no files. See lib.sh for
# targets.
set -euo pipefail
# shellcheck source=scripts/lib.sh
. scripts/lib.sh

# Vendored Yazi flavours and plugins stay as upstream ships them, and
# generated hook files as convert-claude-hooks writes them.
vendored=(dotfiles/yazi/flavors dotfiles/yazi/plugins
  .opencode/plugins/rulesync-hooks.js .pi/extensions/rulesync-hooks.ts)

# The shell a file runs in, in `kind`: from a `# shellcheck shell=` directive
# or a shebang on its first line, else from its extension. Empty for other
# files.
shell_kind() {
  local first=
  kind=
  IFS= read -r first <"$1" || true
  if [[ $first =~ ^'# shellcheck shell='(bash|zsh|dash|ksh|sh)([^[:alnum:]_]|$) ]]; then
    kind=${BASH_REMATCH[1]}
  elif [[ $first == '#!'* && $first =~ (^|[^[:alnum:]_])(bash|zsh|dash|ksh|sh)([^[:alnum:]_]|$) ]]; then
    kind=${BASH_REMATCH[2]}
  else
    case $1 in
    *.sh) kind='sh' ;;
    *.bash) kind=bash ;;
    *.zsh) kind=zsh ;;
    esac
  fi
}

# The linters for each kind of file; other files pass.
lint_files() {
  local f kind
  local -a nix=() python=() lua=() js=() ecma=() data=() yaml=() markdown=() zsh=() shell=()
  for f; do
    case ${f##*/} in
    # Keys and environment files may hold secrets and are not ours to lint.
    *.key | *.pem | .env | .env.*) continue ;;
    *.nix) nix+=("$f") ;;
    *.py) python+=("$f") ;;
    *.lua) lua+=("$f") ;;
    *.js | *.mjs | *.cjs) js+=("$f") ecma+=("$f") ;;
    *.ts | *.tsx | *.mts | *.cts) ecma+=("$f") ;;
    *.json | *.toml) data+=("$f") ;;
    *.yaml | *.yml) yaml+=("$f") ;;
    *.md) markdown+=("$f") ;;
    esac
    shell_kind "$f"
    case $kind in
    '') ;;
    zsh) zsh+=("$f") ;;
    *) shell+=("$kind" "$f") ;;
    esac
  done
  if ((${#nix[@]})) && need statix deadnix; then
    for f in "${nix[@]}"; do
      run statix check "$f"
    done
    run deadnix --fail "${nix[@]}"
  fi
  if ((${#python[@]})) && need ruff; then
    run ruff check --no-cache --no-fix "${python[@]}"
  fi
  if ((${#lua[@]})) && need luajit; then
    for f in "${lua[@]}"; do
      run luajit -b "$f" /dev/null
    done
  fi
  if ((${#js[@]})) && need node; then
    for f in "${js[@]}"; do
      run node --check "$f"
    done
  fi
  # .oxlintrc.jsonc configures the rules. A warning fails the check too.
  if ((${#ecma[@]})) && need oxlint; then
    run oxlint --deny-warnings "${ecma[@]}"
  fi
  # -I: a json.py in the checkout must not shadow the standard library.
  if ((${#data[@]})) && need python3; then
    run python3 -I -c '
import json, pathlib, sys, tomllib
failed = False
for name in sys.argv[1:]:
    parse = tomllib.loads if name.endswith(".toml") else json.loads
    try:
        parse(pathlib.Path(name).read_text())
    except ValueError as error:
        print(f"{name}: {error}", file=sys.stderr)
        failed = True
sys.exit(failed)' "${data[@]}"
  fi
  if ((${#yaml[@]})) && need yamllint; then
    run yamllint -d '{rules: {key-duplicates: enable}}' "${yaml[@]}"
  fi
  if ((${#markdown[@]})) && need lychee; then
    run lychee --offline --include-fragments=anchor-only --no-progress "${markdown[@]}"
  fi
  if ((${#zsh[@]})) && need zsh; then
    for f in "${zsh[@]}"; do
      run zsh -dfn "$f"
    done
  fi
  if ((${#shell[@]})) && need shellcheck; then
    local i
    for ((i = 0; i < ${#shell[@]}; i += 2)); do
      run "${shell[i]}" -n "${shell[i + 1]}"
      run shellcheck -x "${shell[i + 1]}"
    done
  fi
}

# The files of a part, untracked ones included, without the vendored ones
# and symbolic links.
part_files() {
  local -a spec=() files
  local p f
  if [[ $1 == config ]]; then
    spec=("${config_paths[@]}")
  else
    spec=(.)
    for p in "${config_paths[@]}"; do
      spec+=(":!$p")
    done
  fi
  for p in "${vendored[@]}"; do
    spec+=(":!$p")
  done
  mapfile -d '' -t files < <(git ls-files -z --cached --others --exclude-standard -- "${spec[@]}")
  # A deleted file is still in the index.
  for f in "${files[@]}"; do
    [[ -f $f && ! -L $f ]] && printf '%s\0' "$f"
  done
  return 0
}

lint_part() {
  local -a files
  mapfile -d '' -t files < <(part_files "$1")
  lint_files "${files[@]}"
}

# Besides its own files: whitespace errors and secrets in what the branch
# changed, untracked files included.
lint_repo() {
  local f base
  local -a untracked=() scanned=()
  lint_part repo
  base=$(merge_base)
  local -a spec=(.)
  for f in "${vendored[@]}"; do
    spec+=(":!$f")
  done
  diff_check "$base" -- "${spec[@]}" || failed=1
  mapfile -d '' -t untracked < <(git ls-files -z --others --exclude-standard -- "${spec[@]}")
  for f in "${untracked[@]}"; do
    diff_check --no-index -- /dev/null "$f" || failed=1
  done
  while IFS= read -r f; do
    case $f in
    dotfiles/yazi/flavors/* | dotfiles/yazi/plugins/*) continue ;;
    esac
    [[ -f $f && ! -L $f ]] && scanned+=("$f")
  done < <(changed_files | sort -u)
  if ((${#scanned[@]})) && need betterleaks; then
    run betterleaks dir "${betterleaks_scan[@]}" "${scanned[@]}"
  fi
}

lint_file() {
  local f=$1 p
  [[ ! -L $f ]] || return 0
  for p in "${vendored[@]}"; do
    [[ $f != "$p" && $f != "$p"/* ]] || return 0
  done
  lint_files "$f"
}

(($#)) || set -- "${parts[@]}"
for target; do
  case $target in
  config) lint_part config ;;
  repo) lint_repo ;;
  *)
    [[ -f $target ]] || usage "just lint [config|repo|FILE]..."
    lint_file "$target"
    ;;
  esac
done
exit "$failed"
