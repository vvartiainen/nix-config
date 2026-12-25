#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d "${TMPDIR:-/tmp}/test-hooks.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
repo=$tmp/repo
mkdir "$repo"
cp justfile .gitignore .oxfmtrc.jsonc .oxlintrc.jsonc ruff.toml treefmt.toml "$repo/"
cp -R scripts "$repo/"
cd "$repo"
NIX_CONFIG_DEV_ROOT="$(pwd -P)"
export NIX_CONFIG_DEV_ROOT
git init -q
git config user.name test
git config user.email test@example.invalid
git add .
git commit -qm initial

scripts/git-hooks.sh
[[ $(git config --local core.hooksPath) == scripts/git-hooks ]]

mkdir .git/stub
# shellcheck disable=SC2016
printf '#!/bin/sh\necho pnpm-output\nexit "${PNPM_STATUS:-0}"\n' >.git/stub/pnpm
chmod +x .git/stub/pnpm
start() {
  PATH="$PWD/.git/stub:$PATH" NIX_CONFIG_DEV_TOOLS='/dev tools/bin' \
    CLAUDE_ENV_FILE=.git/session-env just agent-start 2>/dev/null <<<"${1:-}"
}
[[ -z $(start) ]]
[[ $(zsh -fc 'PATH=/usr/bin; . .git/session-env; print -r -- $PATH') == '/dev tools/bin:/usr/bin' ]]
[[ $(PNPM_STATUS=1 start '{}') == 'just setup failed'*pnpm-output* ]]

antigravity='{"conversationId":"c","cwd":"/elsewhere"}'
[[ $(start "$antigravity") == '{}' ]]
PNPM_STATUS=1 start "$antigravity" |
  jq -e '.injectSteps[0].systemMessage.systemMessage | contains("pnpm-output")' >/dev/null
[[ $(COPILOT_PROJECT_DIR=$PWD start '{}') == '{}' ]]
COPILOT_PROJECT_DIR=$PWD PNPM_STATUS=1 start '{}' |
  jq -e '.additionalContext | contains("pnpm-output")' >/dev/null

git worktree add -q "$tmp/worktree"
(
  cd "$tmp/worktree"
  [[ $(NIX_CONFIG_DEV_ROOT="$(pwd -P)" just agent-stop <<<'{}') == '{}' ]]
  [[ -s $(git rev-parse --git-path agent-check-ok) ]]
  printf '#!/bin/sh\necho from-the-worktree\n' >scripts/git-hooks/pre-commit
  [[ $(git hook run pre-commit 2>&1) == from-the-worktree ]]
)
[[ ! -e .git/agent-check-ok ]]
[[ $(git hook run pre-commit 2>&1) != *from-the-worktree* ]]

blocks() {
  if git hook run pre-commit >.git/error 2>&1; then
    echo "Expected the pre-commit hook to block: $1" >&2
    exit 1
  fi
  grep -q -- "$1" .git/error
}

# Split so no scanner flags this file.
token="ghp_""aB3dE5fG7hJ9kL1mN3pQ5rS7tU9vW1xY3zA5"
echo "nothing secret" >notes.txt
git add notes.txt
git hook run pre-commit 2>.git/error || {
  cat .git/error >&2; exit 1
}
echo "token = $token" >config.txt
git add config.txt
echo "unstaged fix" >config.txt
blocks config.txt
if grep -qF "$token" .git/error; then
  echo 'The pre-commit output repeats the staged secret' >&2
  exit 1
fi
git reset -q config.txt
rm config.txt

printf '{"missing":}' >broken.json
git add broken.json
echo '{}' >broken.json
blocks broken.json
git add broken.json
printf '{"missing":}' >broken.json
git hook run pre-commit 2>.git/error || {
  cat .git/error >&2; exit 1
}
git checkout -q broken.json

printf '* item\n' >'format me.md'
git add 'format me.md'
blocks 'need formatting'
[[ $(<'format me.md') == '- item' ]]
[[ $(git show ':format me.md') == '* item' ]]
git add 'format me.md'
ln -s 'format me.md' link.md
git add link.md
git hook run pre-commit 2>.git/error || {
  cat .git/error >&2; exit 1
}
printf '* item\n' >'format me.md'
git add 'format me.md'
printf -- '- item\n' >'format me.md'
blocks 'need formatting'
git rm -qf --cached 'format me.md' link.md
rm 'format me.md' link.md

printf 'hidden-value \n' >spaces.txt
git add spaces.txt
blocks 'trailing whitespace'
if grep -q hidden-value .git/error; then
  echo 'The whitespace diagnostic echoes the line' >&2
  exit 1
fi
git reset -q spaces.txt
rm spaces.txt
git commit -qm fixtures

git config core.hooksPath custom
if scripts/git-hooks.sh 2>.git/error; then
  echo 'Expected setup to report the custom hook path' >&2
  exit 1
fi
[[ $(git config core.hooksPath) == custom ]]

[[ $(just agent-stop <<<'{}') == '{}' ]]
[[ -s .git/agent-check-ok ]]
printf '# bad whitespace \n' >>treefmt.toml
status=0
just agent-stop <<<'{}' 2>.git/error || status=$?
[[ $status == 2 ]]
grep -q 'trailing whitespace' .git/error
just agent-stop <<<'{"stop_hook_active":true}' 2>.git/error | jq -e '.systemMessage != null' >/dev/null
COPILOT_PROJECT_DIR=$PWD just agent-stop <<<'{}' 2>/dev/null |
  jq -e '.decision == "block" and (.reason | contains("trailing whitespace"))' >/dev/null
just agent-stop <<<"$antigravity" 2>/dev/null |
  jq -e '.decision == "continue" and (.reason | contains("trailing whitespace"))' >/dev/null
[[ $(COPILOT_PROJECT_DIR=$PWD just agent-stop <<<'{"stop_hook_active":true}' 2>/dev/null) == '{}' ]]
[[ $(just agent-stop <<<'{"conversationId":"c","continuationActive":true}' 2>/dev/null) == '{}' ]]
[[ $(just agent-stop <<<'{"conversationId":"c","terminationReason":"USER_CANCELED"}') == '{}' ]]
git checkout -q treefmt.toml

printf '{a=1;}\n' >example.nix
jq -cn --arg path "$NIX_CONFIG_DEV_ROOT/example.nix" '{tool_input:{file_path:$path}}' |
  just agent-edit
nixfmt --check example.nix
printf '#!/bin/sh\nif then\n' >broken.sh
status=0
jq -cn --arg path "$NIX_CONFIG_DEV_ROOT/broken.sh" '{tool_input:{file_path:$path}}' |
  just agent-edit 2>.git/error || status=$?
[[ $status == 2 ]]
grep -q 'broken.sh' .git/error

printf 'export const answer = {a:1}\n' >example.ts
jq -cn --arg path "$NIX_CONFIG_DEV_ROOT/example.ts" '{tool_input:{file_path:$path}}' |
  just agent-edit
oxfmt --check example.ts

printf '# Example\n\nOne\ntwo.\n\n* item\n' >example.md
jq -cn --arg path "$NIX_CONFIG_DEV_ROOT/example.md" '{tool_input:{file_path:$path}}' |
  just agent-edit
diff <(printf '# Example\n\nOne\ntwo.\n\n- item\n') example.md
printf 'const unused = 1;\n' >unused.ts
status=0
jq -cn --arg path "$NIX_CONFIG_DEV_ROOT/unused.ts" '{tool_input:{file_path:$path}}' |
  just agent-edit 2>.git/error || status=$?
[[ $status == 2 ]]
grep -q 'unused' .git/error

edited() {
  status=0
  just agent-edit <<<"$1" >.git/output 2>.git/error || status=$?
}
printf '#!/bin/sh\nif then\n' >broken.sh
patch='*** Begin Patch\n*** Update File: broken.sh\n@@\n*** End Patch'
for input in '{"path":"broken.sh"}' "{\"command\":\"$patch\"}" "{\"patchText\":\"$patch\"}"; do
  edited "{\"cwd\":\"$NIX_CONFIG_DEV_ROOT\",\"tool_input\":$input}"
  [[ $status == 2 ]]
  grep -q 'Checks failed for broken.sh' .git/error
done
edited '{"conversationId":"c","toolCall":{"args":{"Path":"broken.sh"}},"result":"File written"}'
[[ $status == 0 ]]
jq -e '.overwriteResult | startswith("File written") and contains("Checks failed for broken.sh")' \
  .git/output >/dev/null
COPILOT_PROJECT_DIR=$PWD edited '{"tool_input":{"path":"broken.sh"}}'
jq -e '.additionalContext | contains("Checks failed for broken.sh")' .git/output >/dev/null
