"""Read-only checks for changed repository files: the one engine behind `just lint`,
the Git pre-commit hook and the agent hooks."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile
import time


VENDORED = ("dotfiles/yazi/flavors/", "dotfiles/yazi/plugins/")


def git(root, *args):
    return subprocess.check_output(
        ["git", "--literal-pathspecs", "-C", str(root), *args],
        stderr=subprocess.PIPE,
        timeout=5,
    )


def repository(cwd):
    return Path(os.fsdecode(git(cwd, "rev-parse", "--show-toplevel")).strip())


def changed_names(root, base=None, all_files=False):
    """Changed paths relative to the root, including deleted ones.

    Renames count as a deletion and an addition, so moving code out of a
    tested directory still selects the behavior suites.
    """
    names = git(root, "ls-files", "--others", "--exclude-standard", "-z")
    if all_files:
        names += git(root, "ls-files", "--cached", "-z")
    else:
        names += git(root, "diff", "--no-renames", "--name-only", "-z", base or "HEAD", "--")
        names += git(
            root, "diff", "--cached", "--no-renames", "--name-only", "-z", base or "HEAD", "--"
        )
    return sorted(set(os.fsdecode(names).split("\0")) - {""})


def selected_files(root, base=None, all_files=False, names=None):
    selected = []
    for name in changed_names(root, base, all_files) if names is None else names:
        path = root / name
        if name.startswith(VENDORED) or path.suffix in {".key", ".pem"}:
            continue
        if path.name == ".env" or path.name.startswith(".env."):
            continue
        if not path.is_file() or any(p.is_symlink() for p in (path, *path.parents)):
            continue
        selected.append("./" + name)
    return selected


def shell_kind(path):
    with path.open("rb") as source:
        first_line = source.readline(512).decode(errors="replace")
    directive = re.match(r"# shellcheck shell=(bash|zsh|dash|ksh|sh)\b", first_line)
    if directive:
        return directive[1]
    if first_line.startswith("#!"):
        match = re.search(r"\b(bash|zsh|dash|ksh|sh)\b", first_line)
        if match:
            return match[1]
    return {".sh": "sh", ".bash": "bash", ".zsh": "zsh"}.get(path.suffix)


# betterleaks needs the stdlib regex engine in the agent sandbox; re2 wants a
# writable cache directory. --verbose names the file and line of a finding.
SCAN = ["--redact", "--verbose", "--no-color", "--no-banner", "--log-level", "warn",
        "--regex-engine", "stdlib"]


def commands(root, files, formatting=False, base=None, staged=False):
    if files and not staged:
        yield ["git", "diff", "--check", base or "HEAD", "--", *files]
    if files:
        yield ["git", "diff", "--cached", "--check", base or "HEAD", "--", *files]
    untracked = set(
        os.fsdecode(git(root, "ls-files", "--others", "--exclude-standard", "-z")).split("\0")
    )
    for path in files:
        if path[2:] in untracked:
            yield ["git", "diff", "--no-index", "--check", "--", "/dev/null", path]
    nix = [f for f in files if f.endswith(".nix")]
    for path in nix:
        yield ["statix", "check", path]
    if nix:
        yield ["deadnix", "--fail", *nix]
        if formatting:
            yield ["nixfmt", "--check", *nix]
    python = [f for f in files if f.endswith(".py")]
    if python:
        yield ["ruff", "check", "--no-cache", "--no-fix", *python]
        if formatting:
            yield ["ruff", "format", "--no-cache", "--check", *python]
    lua = [f for f in files if f.endswith(".lua")]
    for path in lua:
        yield ["luajit", "-b", path, os.devnull]
    if lua and formatting:
        yield ["stylua", "--check", "--search-parent-directories", *lua]
    for path in files:
        if path.endswith((".js", ".mjs")):
            yield ["node", "--check", path]
        elif path.endswith(".json"):
            yield [sys.executable, "-B", "-m", "json.tool", path, os.devnull]
        elif path.endswith(".toml"):
            yield [
                sys.executable,
                "-B",
                "-c",
                "import pathlib, sys, tomllib; tomllib.loads(pathlib.Path(sys.argv[1]).read_text())",
                path,
            ]
        elif path.endswith((".yaml", ".yml")):
            yield ["yamllint", "-d", "{rules: {key-duplicates: enable}}", path]
    for path in files:
        kind = shell_kind(root / path)
        if kind == "zsh":
            yield ["zsh", "-dfn", path]
        elif kind:
            yield [kind, "-n", path]
            yield ["shellcheck", path]
            if formatting:
                yield ["shfmt", "-i", "2", "-d", path]
    markdown = [f for f in files if f.endswith(".md")]
    if markdown:
        yield ["lychee", "--offline", "--include-fragments=anchor-only", "--no-progress", *markdown]
    if staged:
        # What the commit records, not the worktree.
        yield ["betterleaks", "git", *SCAN, "--pre-commit", "--staged", "."]
    elif files:
        yield ["betterleaks", "dir", *SCAN, *files]


def diagnostics_only(command, output):
    """Drop the source lines Git echoes after each whitespace diagnostic.

    Hook responses go to the agent, and a line with a trailing space may hold
    a secret. Keep the `file:line: problem` lines.
    """
    if command[:2] != ["git", "diff"] or "--check" not in command:
        return output
    # Git ends lines with \n only; splitlines() would also split a source line
    # at a Unicode separator and let its tail pass as a diagnostic.
    kept = [line for line in output.split("\n") if re.match(r"[^+\-\s].*:\d+: ", line)]
    return "\n".join(kept) + "\n" if kept else ""


def run_commands(root, selected, deadline):
    failures = []
    for command in selected:
        try:
            result = subprocess.run(
                command,
                cwd=root,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                timeout=max(0.01, min(10, deadline - time.monotonic())),
                check=False,
            )
            # Git's no-index mode can return 1 for a clean added file simply
            # because /dev/null differs. Whitespace errors include diagnostics.
            clean_addition = (
                command[:4] == ["git", "diff", "--no-index", "--check"]
                and result.returncode == 1
                and not result.stdout
            )
            if result.returncode and not clean_addition:
                failures.append(
                    " ".join(command) + "\n" + diagnostics_only(command, result.stdout)
                )
        except (OSError, subprocess.TimeoutExpired) as error:
            failures.append(" ".join(command) + "\n" + str(error))
        if time.monotonic() >= deadline:
            failures.append("Validation exceeded 45 seconds; run checks manually.")
            break
    return failures


def check(root, *, base=None, all_files=False, formatting=False, tests=False):
    names = changed_names(root, base, all_files)
    files = selected_files(root, base, all_files, names=names)
    deadline = time.monotonic() + 45
    selected = list(commands(root, files, formatting, base))
    if tests and any(
        not name.startswith(VENDORED)
        and (
            name.startswith(("nix/", "dotfiles/", "tests/"))
            or name in {"flake.nix", "flake.lock", "justfile", "ruff.toml"}
        )
        for name in names
    ):
        selected.append([sys.executable, "-B", "nix/validation/test-repository.py"])
    failures = run_commands(root, selected, deadline)
    return "\n".join(failures)


def pre_commit(root):
    """Lint the staged files and scan the staged changes for secrets."""
    names = os.fsdecode(
        git(root, "diff", "--cached", "--no-renames", "--name-only", "--diff-filter=d", "-z")
    ).split("\0")
    files = selected_files(root, names=[name for name in names if name])
    try:
        base = os.fsdecode(git(root, "rev-parse", "--verify", "HEAD")).strip()
    except subprocess.CalledProcessError:
        # The first commit has no HEAD; compare the index with the empty tree.
        base = os.fsdecode(git(root, "hash-object", "-t", "tree", os.devnull)).strip()
    selected = list(commands(root, files, base=base, staged=True))
    return "\n".join(run_commands(root, selected, time.monotonic() + 45))


def format_command(root, path):
    """The formatter for one file, writing in place; none for other kinds."""
    if path.endswith(".nix"):
        return ["nixfmt", path]
    if path.endswith(".py"):
        return ["ruff", "format", "--no-cache", path]
    if path.endswith(".lua"):
        return ["stylua", "--search-parent-directories", path]
    kind = shell_kind(root / path)
    if kind and kind != "zsh":
        return ["shfmt", "-i", "2", "-w", path]
    return None


def edit_check(root, path):
    """Format one edited file, then lint it with the commands check() uses."""
    deadline = time.monotonic() + 20
    formatter = format_command(root, path)
    failures = run_commands(root, [formatter] if formatter else [], deadline)
    failures += run_commands(root, list(commands(root, [path])), deadline)
    return "\n".join(failures)


def edited_path(root, cwd, payload):
    """Repository-relative path from a tool payload, or None when not checked."""
    tool_input = payload.get("tool_input")
    if not isinstance(tool_input, dict):
        return None
    given = tool_input.get("file_path") or tool_input.get("path")
    if not isinstance(given, str) or not given:
        return None
    # abspath() would collapse `link/..` before the symlink check below.
    if ".." in Path(given).parts:
        return None
    absolute = Path(os.path.abspath(Path(cwd) / given))
    candidates = [absolute]
    try:
        # The root is canonical; the session's cwd may reach it through an alias.
        candidates.append(Path(os.path.realpath(cwd)) / absolute.relative_to(cwd))
    except ValueError:
        pass
    for candidate in candidates:
        try:
            name = candidate.relative_to(root).as_posix()
        except ValueError:
            continue
        break
    else:
        return None
    # Checked before any resolution: a symlinked directory would otherwise
    # point the formatter at its target.
    path = root / name
    if any(p.is_symlink() for p in (path, *path.parents) if p != root and root in p.parents):
        return None
    listed = git(root, "ls-files", "--cached", "--others", "--exclude-standard", "-z", "--", name)
    if not listed or not selected_files(root, names=[name]):
        return None
    return "./" + name


def hook_state(root, session):
    directory = Path(tempfile.gettempdir()) / f"nix-config-check-{os.getuid()}"
    directory.mkdir(mode=0o700, exist_ok=True)
    info = directory.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise OSError("validation state directory must be private and owned by this user")
    key = hashlib.sha256(f"{root}\0{session}".encode()).hexdigest()
    return directory / key


def pass_stamp(state):
    """The last tree that passed, beside the session state, so a turn that
    changed nothing skips the checks."""
    return state.with_name(state.name + ".pass")


def fingerprint(root, base):
    """Key of the checked state: commit, base, index, diff and untracked files."""
    digest = hashlib.sha256()
    for part in (
        git(root, "rev-parse", "HEAD"),
        (base or "").encode(),
        git(root, "diff", "--no-renames", "--binary", "HEAD", "--"),
        git(root, "diff", "--cached", "--no-renames", "--binary", "HEAD", "--"),
    ):
        digest.update(len(part).to_bytes(8, "big") + part)
    for name in os.fsdecode(
        git(root, "ls-files", "--others", "--exclude-standard", "-z")
    ).split("\0"):
        if not name:
            continue
        path = root / name
        try:
            if path.is_symlink():
                content = b"link\0" + os.fsencode(os.readlink(path))
            else:
                content = b"file\0" + path.read_bytes()
        except OSError:
            content = b"missing\0"
        digest.update(name.encode() + b"\0" + hashlib.sha256(content).digest())
    return digest.hexdigest()


def hook(event, configured_repository):
    payload = json.load(sys.stdin)
    if not isinstance(payload, dict):
        return {}
    # Subagents' edits are checked as they happen; their stop is the parent's.
    if event != "edit" and (payload.get("agent_id") or payload.get("agentId")):
        return {}
    cwd = payload.get("cwd")
    if not isinstance(cwd, str) or not cwd:
        return {}
    try:
        root = repository(cwd)
        actual = git(root, "rev-parse", "--path-format=absolute", "--git-common-dir")
        expected = git(
            configured_repository, "rev-parse", "--path-format=absolute", "--git-common-dir"
        )
    except (OSError, subprocess.SubprocessError):
        return {}
    if actual != expected:
        return {}
    if event == "edit":
        path = edited_path(root, cwd, payload)
        failure = edit_check(root, path) if path else ""
        if failure:
            return {
                "decision": "block",
                "reason": (
                    f"Checks failed for {path[2:]}; formatting was already applied. "
                    "Fix the problems below.\n" + failure[:12000]
                ),
            }
        return {}
    session = payload.get("session_id") or payload.get("sessionId")
    if not isinstance(session, str) or not session:
        return {}
    if event == "end":
        state = hook_state(root, session)
        state.unlink(missing_ok=True)
        pass_stamp(state).unlink(missing_ok=True)
        return {}
    if event == "prompt":
        # Remember HEAD so a commit made before Stop cannot hide changed files.
        hook_state(root, session).write_bytes(git(root, "rev-parse", "HEAD"))
        return {}
    base = None
    try:
        state = hook_state(root, session)
        stamp = pass_stamp(state)
        base = state.read_text().strip() if state.exists() else None
        key = fingerprint(root, base)
        if stamp.exists() and stamp.read_text() == key:
            return {}
        failure = check(root, base=base)
        if not failure:
            stamp.write_text(key)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        failure = f"Repository validation unavailable: {error}"
    if failure and payload.get("stop_hook_active"):
        # Checked again after the corrective turn. Do not loop when a missing
        # tool or a pre-existing failure needs the user instead.
        return {
            "systemMessage": (
                "Repository checks still fail after the corrective turn. Report the "
                "remaining failures to the user; the hook will not request another retry.\n"
                + failure[:12000]
            )
        }
    if failure:
        return {
            "decision": "block",
            "reason": (
                "Repository checks failed. Fix issues caused by your changes and rerun "
                f"just lint --base {base or 'HEAD'}. Report pre-existing or unavailable checks without modifying "
                "unrelated files. Do not apply the system or run builds from this hook.\n"
                + failure[:12000]
            ),
        }
    return {}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    scope = parser.add_mutually_exclusive_group()
    scope.add_argument("--all", action="store_true", help="check all owned files")
    scope.add_argument("--base", help="include changes since this Git revision")
    parser.add_argument(
        "--format", action="store_true", help="also check formatting; never write files"
    )
    parser.add_argument("--hook", choices=["prompt", "stop", "end", "edit"])
    parser.add_argument("--git", choices=["pre-commit"], help="run as this Git hook")
    parser.add_argument(
        "--tests", action="store_true", help="also run fast behavior tests for code changes"
    )
    parser.add_argument(
        "--repository", type=Path, help="restrict hooks to this repository and its worktrees"
    )
    args = parser.parse_args()
    if args.hook:
        if args.repository is None:
            parser.error("--hook requires --repository")
        try:
            output = hook(args.hook, args.repository)
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            output = {"decision": "block", "reason": f"Repository validation unavailable: {error}"}
            if args.hook not in {"stop", "edit"}:
                print(output["reason"], file=sys.stderr)
                return 1
        print(json.dumps(output))
        return 0
    try:
        if args.git:
            failure = pre_commit(repository(Path.cwd()))
            if failure:
                print(failure, file=sys.stderr)
                return 1
            return 0
        failure = check(
            repository(Path.cwd()),
            base=args.base,
            all_files=args.all,
            formatting=args.format,
            tests=args.tests,
        )
    except (OSError, subprocess.SubprocessError) as error:
        failure = str(error)
    if failure:
        print(failure, file=sys.stderr)
        return 1
    print("Repository checks passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
