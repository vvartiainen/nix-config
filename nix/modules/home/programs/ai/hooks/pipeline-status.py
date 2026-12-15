"""Deny shell pipelines that hide a check's exit status.

A pipeline reports the status of its last command, so `pytest | tail` exits 0
even when tests fail, and an agent once committed on that false success. This
PreToolUse hook denies such a pipeline unless an earlier `set` command in the
same shell enables `pipefail`. It is a guard against a mistake, not a security
boundary, so commands it cannot parse pass through.
"""

import json
from pathlib import PurePath
import re
import shlex
import sys

CHECKS = {
    "eslint",
    "jest",
    "mypy",
    "nextest",
    "nox",
    "pyright",
    "pytest",
    "ruff",
    "shellcheck",
    "statix",
    "tox",
    "tsc",
    "vitest",
}
# Tools that run a check when their subcommand is one of these words, as in
# `go test`, `python3 -m unittest` or `nix flake check`.
TOOLS = {
    "bun",
    "cargo",
    "deno",
    "dotnet",
    "go",
    "gradle",
    "just",
    "make",
    "mvn",
    "nix",
    "npm",
    "pnpm",
    "poetry",
    "python",
    "python3",
    "swift",
    "uv",
    "yarn",
}
TOOL_CHECKS = CHECKS | {
    "build",
    "check",
    "clippy",
    "lint",
    "test",
    "tests",
    "typecheck",
    "unittest",
    "verify",
    "vet",
}
SEPARATORS = {";", "&&", "||", "&", "\n"}
PIPES = {"|", "|&"}
OPENERS = {"(", "{", "then", "do", "else"}
WRAPPERS = {"command", "env", "exec", "nice", "nohup", "sudo", "time", "timeout"}
WRAPPER_ARGUMENT = re.compile(r"-.*|[0-9.]+[smhd]?")
# Words that lead to the subcommand, as in `npm run test` or `nix flake check`.
RUNNERS = {"exec", "flake", "run"}


def tokens(command):
    lexer = shlex.shlex(command, posix=True, punctuation_chars=True)
    lexer.whitespace = " \t\r"
    # shlex would end a word such as `.#package` at `#`; shells do not.
    lexer.commenters = ""
    return list(lexer)


def pipelines(words):
    """Split tokens into pipelines of stages, keeping groups in one stage."""
    stages, stage, depth = [], [], 0
    for word in words:
        if word in {"(", "{"}:
            depth += 1
        elif word in {")", "}"}:
            depth = max(depth - 1, 0)
        if depth == 0 and word in SEPARATORS:
            yield stages + [stage]
            stages, stage = [], []
        elif depth == 0 and word in PIPES:
            stages.append(stage)
            stage = []
        else:
            stage.append(word)
    yield stages + [stage]


def commands(stage):
    """Yield each simple command in a stage as a list of words."""
    command = []
    for word in stage:
        if word in SEPARATORS or word in PIPES or word in OPENERS:
            yield command
            command = []
        elif word not in {")", "}"}:
            command.append(word)
    yield command


def check_in(command):
    """Return the check a simple command runs, or None."""
    while command and (
        command[0] in WRAPPERS or WRAPPER_ARGUMENT.fullmatch(command[0]) or "=" in command[0]
    ):
        command = command[1:]
    if not command:
        return None
    name = PurePath(command[0]).name
    if name in CHECKS:
        return name
    if name not in TOOLS:
        return None
    words = [word for word in command[1:] if not word.startswith("-")]
    if words and words[0] in RUNNERS:
        words = words[1:]
    if words and PurePath(words[0]).name in TOOL_CHECKS:
        return f"{name} {words[0]}"
    return None


def sets_pipefail(command):
    return command[:1] == ["set"] and "pipefail" in command


def hidden_check(command):
    """Return a check whose status a pipeline in `command` hides, or None."""
    try:
        words = tokens(command)
    except ValueError:
        return None
    pipefail = False
    for stages in pipelines(words):
        if len(stages) == 1:
            pipefail = pipefail or any(sets_pipefail(c) for c in commands(stages[0]))
            continue
        if pipefail:
            continue
        for stage in stages[:-1]:
            for simple in commands(stage):
                found = check_in(simple)
                if found:
                    return found
    return None


def main(argv=None):
    # Antigravity sends camelCase fields and reads a decision from stdout.
    # It treats empty or invalid output as an error and fails open.
    antigravity = (sys.argv[1:] if argv is None else argv) == ["--antigravity"]
    event = json.load(sys.stdin)
    if antigravity:
        command = event.get("toolCall", {}).get("args", {}).get("CommandLine", "")
    else:
        command = event.get("tool_input", {}).get("command", "")
    found = hidden_check(command)
    if not found:
        if antigravity:
            json.dump({}, sys.stdout)
        return
    reason = (
        f"`{found}` runs in a pipeline, which reports the exit status of its "
        "last command, so a failure would look like success. Add "
        "`set -o pipefail;` before the pipeline, or write the output to a "
        "file and read it separately, and rerun."
    )
    if antigravity:
        json.dump({"decision": "deny", "reason": reason}, sys.stdout)
        return
    json.dump(
        {
            "hookSpecificOutput": {
                "hookEventName": "PreToolUse",
                "permissionDecision": "deny",
                "permissionDecisionReason": reason,
            }
        },
        sys.stdout,
    )


if __name__ == "__main__":
    main()
