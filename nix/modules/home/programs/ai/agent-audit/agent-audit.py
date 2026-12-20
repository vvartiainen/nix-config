"""Report what coding agents changed: repositories, installs and transcripts.

Read-only. Combines Git state in the code roots, new entries in the tool
install directories and the Claude, Codex and Pi transcripts, so a change can
be matched with the session that made it. Items without an explanation are
listed first.
"""

import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
from urllib.parse import unquote, urlsplit

SCRATCH = ("/tmp", "/private/tmp", "/var/folders", "/private/var/folders")
SKIP_DIRS = {"node_modules", ".git", ".direnv", "target", "result", ".venv"}
REPO_DEPTH = 3
LOCK_FILES = {
    "package-lock.json",
    "npm-shrinkwrap.json",
    "pnpm-lock.yaml",
    "yarn.lock",
    "bun.lock",
    "bun.lockb",
    "Cargo.lock",
    "go.sum",
    "uv.lock",
    "poetry.lock",
    "Pipfile.lock",
    "Gemfile.lock",
    "flake.lock",
    "Package.resolved",
    "Podfile.lock",
    "composer.lock",
}
DEPENDENCY_FILES = LOCK_FILES | {
    "package.json",
    "Cargo.toml",
    "go.mod",
    "pyproject.toml",
    "Pipfile",
    "Gemfile",
    "flake.nix",
    "mise.toml",
    ".mise.toml",
    ".tool-versions",
    "Package.swift",
    "composer.json",
    "build.gradle",
    "build.gradle.kts",
    "pom.xml",
    "requirements.txt",
    "requirements-dev.txt",
}
# (command prefix, kind). A kind ending in "?" needs a package argument;
# without one the command only installs what the project already declares.
PACKAGE_COMMANDS = [
    (("npm", "install"), "dependency?"),
    (("npm", "i"), "dependency?"),
    (("npm", "add"), "dependency?"),
    (("pnpm", "add"), "dependency?"),
    (("yarn", "add"), "dependency?"),
    (("bun", "add"), "dependency?"),
    (("yarn", "global", "add"), "tool?"),
    (("uv", "add"), "dependency?"),
    (("poetry", "add"), "dependency?"),
    (("cargo", "add"), "dependency?"),
    (("go", "get"), "dependency?"),
    (("pip", "install"), "package?"),
    (("pip3", "install"), "package?"),
    (("python", "-m", "pip", "install"), "package?"),
    (("python3", "-m", "pip", "install"), "package?"),
    (("uv", "pip", "install"), "package?"),
    (("uv", "tool", "install"), "tool?"),
    (("pipx", "install"), "tool?"),
    (("cargo", "install"), "tool?"),
    (("go", "install"), "tool?"),
    (("gem", "install"), "tool?"),
    (("mise", "use"), "tool?"),
    (("mise", "install"), "tool"),
    (("nix", "profile", "install"), "tool?"),
    (("nix", "profile", "add"), "tool?"),
    (("brew", "install"), "tool?"),
    (("npx",), "run?"),
    (("bunx",), "run?"),
    (("pnpm", "dlx"), "run?"),
    (("yarn", "dlx"), "run?"),
    (("npm", "exec"), "run?"),
    (("uvx",), "run?"),
    (("pipx", "run"), "run?"),
]
KIND_ORDER = {"tool": 0, "package": 1, "dependency": 2, "run": 3}
VALUE_FLAGS = {
    "--prefix",
    "-C",
    "--dir",
    "--cwd",
    "--filter",
    "-F",
    "--manifest-path",
    "--python",
    "-p",
    "--index-url",
    "-i",
    "--extra-index-url",
    "--registry",
    "--package",
    "--with",
    "--from",
    "-r",
    "--requirement",
    "-c",
    "--constraint",
}
WRAPPERS = {"sudo", "env", "command", "time", "nohup", "exec"}
SEPARATORS = {"&&", "||", ";", "|", "&", "(", ")", ";;", "|&"}
REDIRECT = re.compile(r"(>>?|<|>&|&>>?|<&|>\||<<-?|<<<)")
HEREDOC = re.compile(r"<<-?\s*(['\"]?)(\w+)\1([^\n]*)\n.*?\n\s*\2(?=\s|$)", re.S)
# Keywords that precede a command in the same segment, segments that hold no
# command, and builtins too common to name the activity.
LEADING_KEYWORDS = {"if", "then", "else", "elif", "while", "until", "do", "!", "{"}
NON_COMMANDS = {"for", "select", "case", "function"}
SHELL_WORDS = {
    "fi",
    "done",
    "esac",
    "}",
    "[[",
    "[",
    "cd",
    "echo",
    "printf",
    "set",
    "export",
    "cat",
    "true",
    "false",
    "sleep",
    "test",
}
ASSIGNMENT = re.compile(r"[A-Za-z_][A-Za-z0-9_]*=.*")
# Git config keys that make host Git run a program.
RISKY_GIT_CONFIG = re.compile(
    r"(core\.(fsmonitor|hookspath|sshcommand|pager|editor|askpass|gitproxy)"
    r"|alias\..*|filter\..*\.(clean|smudge|process)|diff\..*\.(textconv|command)"
    r"|merge\..*\.driver|credential\..*helper|include\.path|includeif\..*"
    r"|uploadpack\.packobjectshook|sequence\.editor|gpg\..*program)"
)
TWO_WORD = {"git", "gh", "fj", "just", "nix", "npm", "pnpm", "cargo", "go", "uv", "brew"}


@dataclass(eq=False)
class Session:
    client: str
    path: Path
    cwd: str = ""
    start: datetime | None = None
    commands: int = 0
    edits: int = 0


@dataclass
class Event:
    time: datetime
    session: Session
    kind: str
    text: str


def parse_since(value, now):
    match = re.fullmatch(r"(\d+)([mhdw])", value)
    if match:
        unit = {"m": "minutes", "h": "hours", "d": "days", "w": "weeks"}[match.group(2)]
        return now - timedelta(**{unit: int(match.group(1))})
    since = datetime.fromisoformat(value)
    return since if since.tzinfo else since.astimezone()


def timestamp(value):
    if not isinstance(value, str):
        return None
    try:
        time = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return time if time.tzinfo else time.astimezone()


def local(time):
    return time.astimezone().strftime("%m-%d %H:%M") if time else "?"


def within(path, root):
    return bool(root) and (path == root or path.startswith(root.rstrip("/") + "/"))


def clip(text, width=140):
    text = " ".join(str(text).split())
    return text if len(text) <= width else text[: width - 1] + "…"


def records(path):
    """JSON objects in a JSONL file; other lines are skipped."""
    try:
        with open(path, encoding="utf-8", errors="replace") as handle:
            for line in handle:
                try:
                    record = json.loads(line)
                except ValueError:
                    continue
                if isinstance(record, dict):
                    yield record
    except OSError:
        return


def recent_files(root, since):
    cutoff = since.timestamp()
    found = []
    if root.is_dir():
        for path in root.rglob("*.jsonl"):
            try:
                if path.stat().st_mtime >= cutoff:
                    found.append(path)
            except OSError:
                continue
    return sorted(found)


def tool_calls(content):
    for item in content if isinstance(content, list) else []:
        if isinstance(item, dict) and item.get("type") in ("tool_use", "toolCall"):
            args = item.get("input") or item.get("arguments")
            if isinstance(args, dict):
                yield item.get("name") or "", args


def read_claude(path, since, events):
    session = Session("Claude", path)
    for record in records(path):
        session.cwd = session.cwd or record.get("cwd") or ""
        time = timestamp(record.get("timestamp"))
        if record.get("type") != "assistant" or not time or time < since:
            continue
        message = record.get("message") if isinstance(record.get("message"), dict) else {}
        for name, args in tool_calls(message.get("content")):
            if name == "Bash" and isinstance(args.get("command"), str):
                session.commands += 1
                kind = "outside" if args.get("dangerouslyDisableSandbox") else "command"
                events.append(Event(time, session, kind, args["command"]))
            elif name in ("Edit", "Write", "MultiEdit", "NotebookEdit"):
                target = args.get("file_path") or args.get("notebook_path")
                if isinstance(target, str):
                    session.edits += 1
                    events.append(Event(time, session, "edit", target))
            else:
                continue
            session.start = session.start or time
    return session


# Codex runs tools from JavaScript; an escalated call carries
# `sandbox_permissions: "require_escalated"` next to its command.
ESCALATED_CALL = re.compile(
    r"exec_command\(\{\s*cmd\s*:\s*(\"(?:\\.|[^\"\\])*\"|`[^`]*`|'(?:\\.|[^'\\])*')"
    r"[^{}]*?sandbox_permissions\s*:\s*[\"']require_escalated"
)


def js_string(literal):
    if literal.startswith('"'):
        try:
            return json.loads(literal)
        except ValueError:
            pass
    return literal[1:-1]


def read_codex(path, since, events):
    session = Session("Codex", path)
    for record in records(path):
        payload = record.get("payload") if isinstance(record.get("payload"), dict) else {}
        if record.get("type") in ("session_meta", "turn_context") and isinstance(
            payload.get("cwd"), str
        ):
            session.cwd = session.cwd or payload["cwd"]
        time = timestamp(record.get("timestamp"))
        if not time or time < since:
            continue
        if payload.get("type") == "custom_tool_call" and isinstance(payload.get("input"), str):
            for match in ESCALATED_CALL.finditer(payload["input"]):
                session.start = session.start or time
                events.append(Event(time, session, "outside", js_string(match.group(1))))
            continue
        item = payload.get("item") if payload.get("type") == "item_completed" else None
        if not isinstance(item, dict):
            continue
        if item.get("type") == "CommandExecution" and isinstance(item.get("command"), list):
            command = item["command"]
            # Codex wraps a script as [shell, "-lc", script].
            text = (
                command[-1]
                if len(command) == 3 and command[1] in ("-lc", "-c")
                else shlex.join(command)
            )
            session.commands += 1
            events.append(Event(time, session, "command", text))
            cwd = item.get("cwd")
            if isinstance(cwd, str) and not session.cwd:
                session.cwd = unquote(urlsplit(cwd).path) if cwd.startswith("file:") else cwd
        elif item.get("type") == "FileChange" and isinstance(item.get("changes"), dict):
            for target in item["changes"]:
                session.edits += 1
                events.append(Event(time, session, "edit", target))
        else:
            continue
        session.start = session.start or time
    return session


def read_pi(path, since, events):
    session = Session("Pi", path)
    for record in records(path):
        if record.get("type") == "session" and isinstance(record.get("cwd"), str):
            session.cwd = record["cwd"]
        message = record.get("message") if isinstance(record.get("message"), dict) else {}
        time = timestamp(record.get("timestamp"))
        if message.get("role") != "assistant" or not time or time < since:
            continue
        for name, args in tool_calls(message.get("content")):
            if name == "bash" and isinstance(args.get("command"), str):
                session.commands += 1
                events.append(Event(time, session, "command", args["command"]))
            elif name in ("edit", "write") and isinstance(args.get("path"), str):
                target = os.path.join(session.cwd, args["path"]) if session.cwd else args["path"]
                session.edits += 1
                events.append(Event(time, session, "edit", target))
            else:
                continue
            session.start = session.start or time
    return session


READERS = {"claude": read_claude, "codex": read_codex, "pi": read_pi}


def read_transcripts(spec, since):
    sessions, events = [], []
    for client, reader in READERS.items():
        for root in spec.get("transcripts", {}).get(client, []):
            for path in recent_files(Path(root), since):
                session = reader(path, since, events)
                if session.start:
                    sessions.append(session)
    events.sort(key=lambda event: event.time)
    sessions.sort(key=lambda session: session.start)
    return sessions, events


def segments(command):
    """Simple commands in a shell string, without wrappers, assignments or redirections."""
    text = HEREDOC.sub(lambda m: f"<< heredoc {m.group(3)}", command)
    text = text.replace("\\\n", " ").replace("\n", " ; ")
    try:
        lexer = shlex.shlex(text, posix=True, punctuation_chars=True)
        lexer.whitespace_split = True
        tokens = list(lexer)
    except ValueError:
        tokens = text.split()
    current, skip = [], False
    for token in tokens + [";"]:
        if skip:
            skip = False
        elif REDIRECT.fullmatch(token):
            if current and current[-1].isdigit():
                current.pop()  # the file descriptor in `2>`
            skip = True
        elif token in SEPARATORS or set(token) <= set("&|;()"):
            while current and (ASSIGNMENT.fullmatch(current[0]) or current[0] in WRAPPERS):
                current.pop(0)
            if current:
                yield current
            current = []
        else:
            current.append(token)


def positional(tokens):
    args, skip = [], False
    for token in tokens:
        if skip:
            skip = False
        elif token.startswith("-"):
            skip = token in VALUE_FLAGS
        else:
            args.append(token)
    return args


def package_activity(command):
    """(kind, packages, command) for each package install or one-off package run."""
    for tokens in segments(command):
        tokens = [os.path.basename(tokens[0]), *tokens[1:]]
        for prefix, kind in PACKAGE_COMMANDS:
            if tuple(tokens[: len(prefix)]) != prefix:
                continue
            args = positional(tokens[len(prefix) :])
            if kind.endswith("?"):
                kind = kind[:-1]
                if not args or (prefix[0] == "go" and all(arg.startswith(".") for arg in args)):
                    break
            if kind == "dependency" and {"-g", "--global"} & set(tokens):
                kind = "tool"
            packages = args[:1] if kind == "run" else args
            yield kind, " ".join(packages) or "(declared)", " ".join(tokens)
            break


def split_version(spec):
    """(name, version) for npm, Go and Cargo `name@version` and pip `name==version` specs."""
    at = spec.rfind("@")
    if at > 0 and at > spec.rfind("/"):
        return spec[:at], spec[at + 1 :]
    match = re.fullmatch(r"([^=<>!~\[]+)(?:\[[^\]]*\])?((?:==|>=|<=|~=|!=|>|<).+)", spec)
    if match:
        return match.group(1), match.group(2).removeprefix("==")
    return spec, ""


def command_name(command):
    for tokens in segments(command):
        while tokens and tokens[0] in LEADING_KEYWORDS:
            tokens = tokens[1:]
        if not tokens or tokens[0] in NON_COMMANDS:
            continue
        name = os.path.basename(tokens[0])
        if name in SHELL_WORDS or not re.fullmatch(r"[\w.+-]+", name) or name.startswith("-"):
            continue
        second = [t for t in tokens[1:2] if not t.startswith("-")] if name in TWO_WORD else []
        return " ".join([name, *second])
    return "?"


def git(repo, *args):
    try:
        result = subprocess.run(
            ["git", "-C", str(repo), *args],
            capture_output=True,
            text=True,
            timeout=30,
            env={**os.environ, "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0"},
        )
    except (OSError, subprocess.TimeoutExpired):
        return None
    return result.stdout if result.returncode == 0 else None


def checkouts(roots):
    """Directories holding a `.git` entry, up to REPO_DEPTH below each root."""
    found = set()
    for root in map(Path, roots):
        pending = [(root, 0)]
        while pending:
            directory, depth = pending.pop()
            if directory != root and (directory / ".git").exists():
                found.add(directory)
            if depth >= REPO_DEPTH:
                continue
            try:
                children = list(directory.iterdir())
            except OSError:
                continue
            for child in children:
                if child.name not in SKIP_DIRS and child.is_dir() and not child.is_symlink():
                    pending.append((child, depth + 1))
    return sorted(found)


def added_lines(diff):
    return [
        line[1:].strip()
        for line in diff.splitlines()
        if line.startswith("+") and not line.startswith("+++") and line[1:].strip()
    ]


@dataclass
class Repo:
    path: Path
    commits: list = field(default_factory=list)
    uncommitted: list = field(default_factory=list)
    # File -> added manifest lines, from commits and uncommitted changes.
    dependencies: dict = field(default_factory=lambda: defaultdict(list))
    attention: list = field(default_factory=list)
    config_changed: bool = False


def scan_repositories(roots, since):
    cutoff = since.timestamp()
    repos = {}
    for checkout in checkouts(roots):
        common = git(checkout, "rev-parse", "--path-format=absolute", "--git-common-dir")
        if not common:
            continue
        common = Path(common.strip())
        repo = repos.get(common)
        if repo is None:
            repo = repos[common] = Repo(common.parent if common.name == ".git" else common)
            scan_history(repo, common, since, cutoff)
        scan_worktree(repo, checkout, cutoff)
    return [
        repo
        for repo in repos.values()
        if repo.commits or repo.uncommitted or repo.attention or repo.config_changed
    ]


def note_dependency(repo, name, diff):
    lines = repo.dependencies[name]
    if os.path.basename(name) not in LOCK_FILES:
        lines.extend(line for line in added_lines(diff) if line not in lines)


def scan_history(repo, common, since, cutoff):
    log = (
        git(
            repo.path,
            "log",
            "--branches",
            f"--since={since.isoformat()}",
            "--format=%x00%h%x09%cI%x09%s",
            "--name-only",
        )
        or ""
    )
    for entry in log.split("\0")[1:]:
        header, _, files = entry.partition("\n")
        sha, date, subject = (header.split("\t", 2) + ["", ""])[:3]
        repo.commits.append((timestamp(date), sha, subject))
        for name in filter(None, files.splitlines()):
            if os.path.basename(name) in DEPENDENCY_FILES:
                diff = git(repo.path, "show", "--format=", "-U0", sha, "--", name) or ""
                note_dependency(repo, name, diff)
    config = common / "config"
    try:
        repo.config_changed = config.stat().st_mtime >= cutoff
    except OSError:
        pass
    if repo.config_changed:
        for line in (git(repo.path, "config", "--file", str(config), "--list") or "").splitlines():
            if RISKY_GIT_CONFIG.fullmatch(line.partition("=")[0]):
                repo.attention.append(f"Git config `{config}` changed and sets `{clip(line, 100)}`")
    for hook in sorted((common / "hooks").glob("*")):
        try:
            changed = hook.stat().st_mtime >= cutoff
        except OSError:
            continue
        if changed and not hook.name.endswith(".sample"):
            repo.attention.append(f"Git hook added or changed: `{hook}`")


def scan_worktree(repo, checkout, cutoff):
    status = git(checkout, "status", "--porcelain=v1", "-z", "--untracked-files=all") or ""
    entries = status.split("\0")
    recent = []
    index = 0
    while index < len(entries):
        entry = entries[index]
        index += 1
        if len(entry) < 4:
            continue
        if entry[0] in "RC":
            index += 1  # the rename source follows
        name = entry[3:]
        try:
            if (checkout / name).lstat().st_mtime < cutoff:
                continue
        except OSError:
            pass  # deleted
        recent.append(name)
    if not recent:
        return
    repo.uncommitted.append((checkout, len(recent)))
    for name in recent:
        if os.path.basename(name) in DEPENDENCY_FILES:
            diff = git(checkout, "diff", "-U0", "HEAD", "--", name) or ""
            note_dependency(repo, f"{name} (uncommitted in {checkout.name})", diff)


def scan_installs(dirs, since):
    """Entries in tool install directories created or changed since the cutoff."""
    cutoff = since.timestamp()
    found = []
    for spec in dirs:
        pending = [(Path(spec["path"]), 1)]
        while pending:
            directory, level = pending.pop()
            try:
                children = list(directory.iterdir())
            except OSError:
                continue
            for child in children:
                if level < spec.get("depth", 1) and child.is_dir() and not child.is_symlink():
                    pending.append((child, level + 1))
                    continue
                try:
                    stat = child.lstat()
                except OSError:
                    continue
                if stat.st_mtime >= cutoff:
                    found.append((datetime.fromtimestamp(stat.st_mtime).astimezone(), child))
    return sorted(found)


def install_cause(path, activity):
    """What most likely created an install directory entry, if anything."""
    try:
        if path.is_symlink() and os.readlink(path).startswith("/nix/store/"):
            return "Nix-managed link"
    except OSError:
        pass
    stem = re.sub(r"[-_.@]?v?\d[\w.]*$", "", path.name)
    for event, kind, packages, command in reversed(activity):
        if kind == "run":
            continue
        words = set(re.split(r"[\s/@=]+", f"{packages} {command}"))
        if {path.name, stem} & words or (len(stem) > 3 and stem in packages):
            return f"`{clip(command, 80)}` ({event.session.client}, {local(event.time)})"
    return None


class Report:
    def __init__(self, home):
        self.home = home
        self.lines = []

    def short(self, path):
        text = str(path)
        return "~" + text[len(self.home) :] if text.startswith(self.home + "/") else text

    def add(self, *lines):
        self.lines.extend(lines)

    def section(self, title, intro=None):
        self.add(f"## {title}", "")
        if intro:
            self.add(intro, "")

    def table(self, headers, rows, empty):
        if not rows:
            self.add(empty, "")
            return

        def cell(value):
            return str(value).replace("|", "\\|").replace("\n", " ")

        self.add("| " + " | ".join(headers) + " |", "|" + "---|" * len(headers))
        self.add(*("| " + " | ".join(cell(value) for value in row) + " |" for row in rows))
        self.add("")


def render(spec, since, now, details=False, home=None):
    home = home or os.path.expanduser("~")
    roots = spec.get("codeRoots", [])
    sessions, events = read_transcripts(spec, since)
    repos = scan_repositories(roots, since)
    installs = scan_installs(spec.get("installDirs", []), since)
    activity = [
        (event, kind, packages, command)
        for event in events
        if event.kind in ("command", "outside")
        for kind, packages, command in package_activity(event.text)
    ]
    edits = [
        event
        for event in events
        if event.kind == "edit"
        and not within(event.text, event.session.cwd)
        and not any(within(event.text, root) for root in (*SCRATCH, *roots))
    ]
    cross_repo = Counter(
        event.session
        for event in events
        if event.kind == "edit"
        and not within(event.text, event.session.cwd)
        and any(within(event.text, root) for root in roots)
    )
    out = Report(home)
    out.add(
        f"# Agent audit since {since.astimezone():%Y-%m-%d %H:%M}",
        "",
        f"Generated {now.astimezone():%Y-%m-%d %H:%M}.",
        "",
    )

    attention = [
        f"Unexplained entry in an install directory: `{out.short(path)}` ({local(when)})"
        for when, path in installs
        if not install_cause(path, activity)
    ]
    attention += [
        f"{event.session.client} edited `{out.short(event.text)}` outside the code roots "
        f"({local(event.time)}, session in `{out.short(event.session.cwd)}`)"
        for event in edits
    ]
    for repo in repos:
        attention += repo.attention
    out.section(
        "Attention", "Changes that no transcript explains and edits outside the code roots."
    )
    out.add(*([f"- {line}" for line in attention] or ["Nothing found."]), "")

    totals = Counter(session.client for session in sessions)
    outside = [event for event in events if event.kind == "outside"]
    out.section("Summary")
    out.add(
        "- Sessions: "
        + (", ".join(f"{client} {count}" for client, count in sorted(totals.items())) or "none"),
        f"- Commands: {sum(session.commands for session in sessions)}, "
        f"{len(outside)} of them outside the sandbox",
        f"- File edits: {sum(session.edits for session in sessions)}, "
        f"{sum(cross_repo.values())} in another repository than the session's",
        f"- Repositories with changes: {len(repos)}",
        "",
    )

    out.section(
        "Packages",
        "Dependencies added, tools and packages installed, and packages run without "
        "installing (npx, uvx and similar).",
    )
    # One row per package: versions of the same package merge, and a command
    # that names several packages adds a row for each.
    grouped = {}
    for event, kind, packages, command in activity:
        for spec in packages.split():
            name, version = split_version(spec)
            entry = grouped.setdefault((kind, name), [0, set(), set(), set(), event.time, command])
            entry[0] += 1
            entry[1].add(version or "unpinned")
            entry[2].add(event.session.client)
            entry[3].add(out.short(event.session.cwd))
            entry[4], entry[5] = event.time, command
    rows = [
        (
            kind,
            f"`{clip(name, 60)}`",
            "—" if versions == {"unpinned"} else clip(", ".join(sorted(versions)), 40),
            count,
            ", ".join(sorted(clients)),
            clip(", ".join(sorted(cwds)), 80),
            local(last),
            f"`{clip(command, 80)}`",
        )
        for (kind, name), (count, versions, clients, cwds, last, command) in sorted(
            grouped.items(), key=lambda item: (KIND_ORDER.get(item[0][0], 9), item[0][1])
        )
    ]
    out.table(
        ["Kind", "Package", "Versions", "Times", "Clients", "Sessions", "Last", "Last command"],
        rows,
        "None.",
    )

    out.section(
        "Commands outside the sandbox",
        "Claude commands with the sandbox disabled and Codex escalation requests. "
        "Forge, fetch and push commands that always run on the host are not included.",
    )
    per_session = defaultdict(Counter)
    for event in outside:
        per_session[event.session.client, event.session.cwd][command_name(event.text)] += 1
    out.table(
        ["Working directory", "Client", "Count", "Commands"],
        [
            (
                f"`{out.short(cwd)}`",
                client,
                sum(names.values()),
                ", ".join(
                    f"{name} ×{count}" if count > 1 else name
                    for name, count in names.most_common(8)
                ),
            )
            for (client, cwd), names in per_session.items()
        ],
        "None.",
    )
    if details and outside:
        out.table(
            ["Time", "Client", "Command"],
            [(local(e.time), e.session.client, f"`{clip(e.text, 200)}`") for e in outside],
            "",
        )

    out.section("Install directories")
    out.table(
        ["Changed", "Path", "Likely cause"],
        [
            (
                local(when),
                f"`{out.short(path)}`",
                install_cause(path, activity) or "**unexplained**",
            )
            for when, path in installs
        ],
        "No changes.",
    )

    out.section(
        "Repositories",
        "Commits on local branches, recently changed uncommitted files and dependency files.",
    )
    if not repos:
        out.add("No changes.", "")
    for repo in sorted(repos, key=lambda repo: str(repo.path)):
        out.add(f"### {out.short(repo.path)}", "")
        if repo.commits:
            out.add(f"- {len(repo.commits)} commits:")
            out.add(
                *(
                    f"  - {local(when)} `{sha}` {clip(subject, 100)}"
                    for when, sha, subject in repo.commits[:8]
                )
            )
            if len(repo.commits) > 8:
                out.add(f"  - … {len(repo.commits) - 8} more")
        for checkout, count in repo.uncommitted:
            out.add(f"- {count} uncommitted files changed in `{out.short(checkout)}`")
        for name, lines in sorted(repo.dependencies.items()):
            out.add(f"- `{name}` changed" + (", added lines:" if lines else ""))
            out.add(*(f"  - `{clip(line, 120)}`" for line in lines[:10]))
            if len(lines) > 10:
                out.add(f"  - … {len(lines) - 10} more")
        if repo.config_changed and not repo.attention:
            out.add("- Git config changed (no keys that run programs)")
        out.add("")

    out.section("Sessions")
    out.table(
        ["Started", "Client", "Working directory", "Commands", "Edits", "Other repos"],
        [
            (
                local(s.start),
                s.client,
                f"`{out.short(s.cwd)}`",
                s.commands,
                s.edits,
                cross_repo[s] or "",
            )
            for s in sessions
        ],
        "No sessions.",
    )
    return "\n".join(out.lines).rstrip() + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(prog="agent-audit", description=__doc__.splitlines()[0])
    parser.add_argument("spec", type=Path, help=argparse.SUPPRESS)
    parser.add_argument(
        "--since", default="1d", help="window: 1d, 12h, 30m, 2w or an ISO date (default 1d)"
    )
    parser.add_argument(
        "--details", action="store_true", help="list every command run outside the sandbox"
    )
    parser.add_argument("-o", "--output", type=Path, help="write the Markdown report to this file")
    args = parser.parse_args(argv)
    now = datetime.now(timezone.utc)
    try:
        since = parse_since(args.since, now)
    except ValueError:
        parser.error(f"--since: expected 1d, 12h, 30m, 2w or an ISO date, not {args.since!r}")
    text = render(json.loads(args.spec.read_text()), since, now, details=args.details)
    if args.output:
        args.output.write_text(text)
    else:
        sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
