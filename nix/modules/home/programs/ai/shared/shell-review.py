"""Classify Claude shell commands before native permission and sandbox checks.

Apply the shared review, deny and host rules to each command part.
Unmatched commands defer to Claude's native rules and sandbox.
"""

import fnmatch
import json
from pathlib import PurePosixPath
import re
import shlex
import sys


def prefix(argv, prefixes):
    return any(argv[:len(rule)] == rule for rule in prefixes)


SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}
WRAPPERS = {
    "env", "command", "builtin", "exec", "xargs", "time", "timeout", "nohup",
    "nice", "parallel",
}
KEYWORDS = {
    "if", "then", "else", "elif", "fi", "for", "while", "until", "do", "done",
    "case", "esac", "function", "{", "}", "!",
}
PUNCTUATION = ";&|<>()\n"
ASSIGNMENT = re.compile(r"[A-Za-z_][A-Za-z_0-9]*=")
RANK = {"allow": 0, "ask": 1, "deny": 2}
MAX_DEPTH = 4


def mask_literal_heredocs(command):
    """Hide quoted heredoc data from shell rules, preserving executable headers.

    Unquoted bodies can expand shell commands, so keep scanning those. Fall
    back to the original input for headers we cannot parse or missing endings.
    This is only for Claude's shell scan, never a grant of permission.
    """
    lines = iter(command.splitlines(keepends=True))
    output = []
    word = re.compile(r"(?:'[^'\n]*'|\"[^\"$`\\\n]*\"|\\[^\n]|[A-Za-z0-9_])+")
    for line in lines:
        pending, pieces = [], []
        i = start = 0
        while i < len(line):
            char = line[i]
            if char == "#" and (i == 0 or line[i - 1] in " \t\r\n;&|()<>"):
                break
            if char == "`" or line.startswith("$(", i):
                return command
            if char == "\\":
                i += 2
                continue
            if char in "'\"":
                quote = char
                i += 1
                while i < len(line) and line[i] != quote:
                    if quote == '"' and (line[i] == "`" or line.startswith("$(", i)):
                        return command
                    i += 2 if quote == '"' and line[i] == "\\" else 1
                if i == len(line):
                    return command
                i += 1
                continue
            if line.startswith("<<<", i):
                i += 3
                continue
            if not line.startswith("<<", i):
                i += 1
                continue
            operator = i
            i += 2
            tabs = line[i:i + 1] == "-"
            i += tabs
            while i < len(line) and line[i] in " \t":
                i += 1
            match = word.match(line, i)
            if not match or (match.end() < len(line) and line[match.end()] not in " \t\r\n;&|)"):
                return command
            raw = match.group()
            delimiter = shlex.split(raw)[0]
            literal = any(c in raw for c in "'\"\\")
            pending.append((delimiter, tabs, literal))
            i = match.end()
            if literal:
                pieces.append(line[start:operator])
                start = i
        output.append("".join(pieces) + line[start:])
        for delimiter, tabs, literal in pending:
            for body in lines:
                text = body.lstrip("\t") if tabs else body
                if text.rstrip("\n") == delimiter:
                    if not literal:
                        output.append(body)
                    break
                if not literal:
                    output.append(body)
            else:
                return command
    return "".join(output)


def rule_decision(argv, policy):
    """Match the policy lists; None when no rule applies."""
    argv = list(argv)
    argv[0] = PurePosixPath(argv[0]).name
    text = " ".join(argv)
    if prefix(argv, policy["denied"]) or any(
        fnmatch.fnmatchcase(text, pattern) for pattern in policy["deniedPatterns"]
    ):
        return "deny"
    # Catch combined short flags and reordered options for git clean.
    if argv[:2] == ["git", "clean"] and any(
        arg == "--force" or (arg.startswith("-") and not arg.startswith("--") and "f" in arg[1:])
        for arg in argv[2:]
    ):
        return "deny"
    if prefix(argv, policy["review"]):
        return "ask"
    if argv in policy["hostExact"] or prefix(argv, policy["hostInspection"]):
        return "allow"
    if argv[0] in {PurePosixPath(exe).name for exe in policy["hostExecutables"]}:
        return "ask"
    return None


def strip_git_options(argv):
    i = 1
    while i < len(argv) and argv[i].startswith("-"):
        i += 2 if argv[i] in ("-C", "-c") else 1
    return [argv[0], *argv[i:]]


def scan_command(argv, policy, depth):
    """Look through wrappers for a matching rule; unmatched parts are allowed."""
    if depth > MAX_DEPTH:
        return "ask"
    while argv and (argv[0] in KEYWORDS or ASSIGNMENT.match(argv[0])):
        argv = argv[1:]
    if not argv:
        return "allow"
    decision = rule_decision(argv, policy)
    if decision:
        return decision
    name = PurePosixPath(argv[0]).name
    if name == "git" and len(argv) > 1 and argv[1].startswith("-"):
        return scan_command(strip_git_options(argv), policy, depth + 1)
    if name == "eval":
        return decide(" ".join(argv[1:]), policy, depth=depth + 1)
    if name in SHELLS:
        for i, arg in enumerate(argv[1:-1], start=1):
            if re.fullmatch(r"-[A-Za-z]*c[A-Za-z]*", arg):
                return decide(argv[i + 1], policy, depth=depth + 1)
        return "allow"
    if name == "find":
        decisions = [
            scan_command(argv[i + 1:], policy, depth + 1)
            for i, arg in enumerate(argv)
            if arg in FIND_EXEC
        ]
        return max(decisions, key=RANK.get, default="allow")
    if name in WRAPPERS:
        return scan_command(wrapped_command(name, argv), policy, depth + 1)
    return "allow"


FIND_EXEC = {"-exec", "-execdir", "-ok", "-okdir"}
# Wrapper options that take a separate value, so the value isn't the command.
WRAPPER_VALUES = {
    "env": {"-u", "--unset", "-C", "--chdir", "-S", "--split-string"},
    "xargs": {"-n", "-I", "-L", "-P", "-s", "-d", "-E", "-a", "--max-args",
              "--replace", "--max-lines", "--max-procs", "--delimiter", "--arg-file"},
    "timeout": {"-s", "--signal", "-k", "--kill-after"},
    "nice": {"-n", "--adjustment"},
    "parallel": {"-j", "--jobs", "-S", "--sshlogin", "--delay"},
}
# Positional arguments a wrapper takes before the command.
WRAPPER_POSITIONALS = {"timeout": 1}


def wrapped_command(name, argv):
    """The command a wrapper runs, after its own options and arguments."""
    values = WRAPPER_VALUES.get(name, set())
    positionals = WRAPPER_POSITIONALS.get(name, 0)
    i = 1
    while i < len(argv):
        arg = argv[i]
        if arg == "--":
            i += 1
            break
        if arg.startswith("-") and arg != "-":
            i += 2 if arg in values else 1
        elif name == "env" and ASSIGNMENT.match(arg):
            i += 1
        elif positionals:
            positionals -= 1
            i += 1
        else:
            break
    return argv[i:]


def decide(command, policy, depth=0):
    if not isinstance(command, str) or not command.strip():
        return "allow"
    command = mask_literal_heredocs(command)
    try:
        lexer = shlex.shlex(command, posix=True, punctuation_chars=PUNCTUATION)
        lexer.whitespace = " \t\r"
        tokens = list(lexer)
    except ValueError:
        return "allow"
    # Split at operators, redirects, substitutions and expansions so that
    # inner commands are checked on their own.
    units, current = [], []
    for token in tokens:
        if token in ("$", "`") or (token and all(char in PUNCTUATION for char in token)):
            if current:
                units.append(current)
                current = []
        else:
            current.append(token)
    if current:
        units.append(current)
    decisions = [scan_command(unit, policy, depth) for unit in units]
    return max(decisions, key=RANK.get, default="allow")


def main():
    (policy_file,) = sys.argv[1:]
    try:
        with open(policy_file) as source:
            policy = json.load(source)
        request = json.load(sys.stdin)
        decision = decide(request.get("tool_input", {}).get("command"), policy)
    except Exception:
        # Report a denial without echoing potentially sensitive command text.
        decision = "deny"
    reason = "Shared AI policy: review host/remote operations; protect credentials and destructive actions."
    if decision == "allow":
        # Defer to Claude's normal permission/sandbox flow; never grant an
        # unsandboxed retry from a hook.
        response = {}
    else:
        response = {"hookSpecificOutput": {
            "hookEventName": "PreToolUse", "permissionDecision": decision,
            "permissionDecisionReason": reason,
        }}
    print(json.dumps(response))


if __name__ == "__main__":
    main()
