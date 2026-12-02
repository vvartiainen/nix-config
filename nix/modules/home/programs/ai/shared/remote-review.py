"""Review unsandboxed fetches and pulls; never execute the requested command.

Only a literal standalone invocation with known options can defer to existing
permissions. Unknown syntax/options ask rather than guessing Git's grammar.
Agents can write Git hooks and submodule config, which a host fetch or pull
would run, so repositories with either also ask.
"""

import json
import os
import re
import shlex
import subprocess
import sys


FLAGS = set("""--all --append --atomic --dry-run --force --keep --multiple
--prefetch --prune --prune-tags --no-prune --no-prune-tags --tags --no-tags
--quiet --verbose --progress --no-progress --update-shallow
--unshallow --no-recurse-submodules --recurse-submodules --no-write-fetch-head
--write-fetch-head --no-auto-maintenance --auto-maintenance --no-auto-gc
--auto-gc --no-write-commit-graph --write-commit-graph --no-show-forced-updates
--show-forced-updates --ipv4 --ipv6 --negotiate-only --no-keep""".split())
VALUES = set("""--depth --deepen --shallow-since --shallow-exclude --jobs
--negotiation-tip --filter --server-option --submodule-prefix""".split())
OPTIONAL_VALUES = {"--recurse-submodules": {"yes", "on-demand", "no"}}
# Merge options are pull-only. Strategies (-s, -X) and editors still ask.
PULL_FLAGS = set("""--rebase --no-rebase --ff --no-ff --ff-only --autostash
--no-autostash --no-edit --stat --no-stat""".split())
PULL_OPTIONAL_VALUES = {"--rebase": {"true", "false", "merges"}}
SHORT_FLAGS = {"fetch": "afkptqvn46", "pull": "afkptqvn46r"}


def git_output(git, cwd, *args):
    return subprocess.run(
        [git, "--no-optional-locks", "-c", "core.fsmonitor=", *args],
        env={**os.environ, "GIT_CONFIG_NOSYSTEM": "1"},
        cwd=cwd, check=True, capture_output=True,
        text=True, timeout=5,
    ).stdout


def runs_repository_code(git, cwd):
    """Whether active hooks or submodules could run agent-written code."""
    hooks, common = git_output(
        git, cwd, "rev-parse", "--path-format=absolute",
        "--git-path", "hooks", "--git-common-dir",
    ).splitlines()
    # Fetch runs reference-transaction; pull adds merge and checkout hooks.
    if os.path.isdir(hooks) and any(
        not name.endswith(".sample") for name in os.listdir(hooks)
    ):
        return True
    # Submodule config and hooks are agent-writable and run on recursion.
    return os.path.exists(os.path.join(common, "modules"))


def needs_review(command, cwd, git="git"):
    if not isinstance(command, str):
        return True
    try:
        argv = shlex.split(command)
    except ValueError:
        return True
    # Tokenize before looking for both words so quoted/escaped spellings of
    # git and fetch still count. This intentionally also reviews literal
    # arguments such as rg 'git fetch': shlex is not a full shell parser.
    words = " ".join(argv)
    if not re.search(r"\bgit\b", words) or not re.search(r"\b(fetch|pull)\b", words):
        return False
    # A plain log search cannot fetch. Do not exempt compounds, substitutions
    # or other shell syntax merely because they start with git log.
    if argv[:2] == ["git", "log"] and not re.search(
        r"[\n\r\x00$`;&|<>(){}*?\[\]#!\\]", command
    ):
        return False
    if argv[:1] != ["git"] or argv[1:2] not in (["fetch"], ["pull"]):
        return True
    subcommand = argv[1]
    flags, optional_values = FLAGS, OPTIONAL_VALUES
    if subcommand == "pull":
        flags = FLAGS | PULL_FLAGS
        optional_values = {**OPTIONAL_VALUES, **PULL_OPTIONAL_VALUES}
    # shlex is a tokenizer, not a shell parser. Reject expansions, operators,
    # comments, globs, tildes and escapes even inside quotes (conservative by design).
    # Keep whitespace canonical too: permission patterns may only match one space.
    if re.search(r"[\n\r\x00$`;&|<>(){}*?\[\]#!\\]", command):
        return True
    if "~" in command or "  " in command or re.search(r"[^\S ]", command):
        return True
    if any(arg.startswith("--upload-pack") or arg.startswith("-u") for arg in argv[2:]):
        return True
    operands = []
    multiple = all_remotes = end_options = False
    args = iter(argv[2:])
    for arg in args:
        if not end_options and arg == "--":
            end_options = True
        elif not end_options and arg.startswith("--"):
            option, equal, value = arg.partition("=")
            if option in VALUES:
                if not equal:
                    value = next(args, None)
                if not value or value.startswith("-"):
                    return True
            elif equal:
                if value not in optional_values.get(option, set()):
                    return True
            elif option not in flags:
                return True
            multiple |= option in {"--multiple", "--prefetch"}
            all_remotes |= option == "--all"
        elif not end_options and arg.startswith("-"):
            # -u is --upload-pack; unknown/argument-taking short options ask.
            if len(arg) == 1 or any(flag not in SHORT_FLAGS[subcommand] for flag in arg[1:]):
                return True
        else:
            operands.append(arg)
    # Explicit destinations can update local branches and refs outside the
    # active worktree. Let native Git use the configured tracking refspec.
    if any(":" in operand for operand in operands) or not isinstance(cwd, str) or not cwd:
        return True
    try:
        remotes = set(git_output(git, cwd, "remote").splitlines())
        if runs_repository_code(git, cwd):
            return True
    except (OSError, subprocess.SubprocessError, UnicodeError, ValueError):
        return True
    if all_remotes:
        return bool(operands)
    repositories = operands if multiple else operands[:1]
    return any(repository not in remotes for repository in repositories)


def runs_remote_command(command):
    """Whether a command position, not quoted text, starts git fetch or pull."""
    return isinstance(command, str) and re.search(
        r"(^|[;&|(\n`]|\$\()\s*git\s+(fetch|pull)(\s|$)", command
    )


def main():
    git = sys.argv[1] if len(sys.argv) > 1 else "git"
    # Claude can ask. Codex hooks can only deny, and its prefix rules allow
    # any git fetch or git pull, including one inside a compound command.
    decision = sys.argv[2] if len(sys.argv) > 2 else "ask"
    command = None
    try:
        request = json.load(sys.stdin)
        command = request.get("tool_input", {}).get("command")
        review = needs_review(command, request.get("cwd"), git)
    except Exception:
        review = True
    if decision == "deny" and not runs_remote_command(command):
        review = False
    response = {}
    if review:
        response = {"hookSpecificOutput": {
            "hookEventName": "PreToolUse", "permissionDecision": decision,
            "permissionDecisionReason": "Fetch and pull need review unless they are standalone commands with configured remote names and known options, in a repository without Git hooks or submodules.",
        }}
    print(json.dumps(response))


if __name__ == "__main__":
    main()
