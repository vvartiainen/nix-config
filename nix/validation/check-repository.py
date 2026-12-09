"""Read-only checks for changed repository files: the one engine behind `just lint`,
the Git pre-commit hook and the agent hooks."""

import argparse
import json
import os
from pathlib import Path
import re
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


def common_dir(cwd):
    """The Git directory a checkout and its linked worktrees share."""
    path = git(cwd, "rev-parse", "--path-format=absolute", "--git-common-dir")
    return Path(os.fsdecode(path).strip()).resolve()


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


def commands(root, files, formatting=False, base=None):
    if files:
        yield ["git", "diff", "--check", base or "HEAD", "--", *files]
        yield ["git", "diff", "--cached", "--check", base or "HEAD", "--", *files]
    untracked = set(
        os.fsdecode(git(root, "ls-files", "--others", "--exclude-standard", "-z")).split("\0")
    )
    for path in files:
        if path[2:] in untracked:
            yield ["git", "diff", "--no-index", "--check", "--", "/dev/null", path]
    yield from lint_commands(root, files, formatting)
    if files:
        yield ["betterleaks", "dir", *SCAN, *files]


def lint_commands(root, files, formatting=False):
    """Linters that read only the files under the root, not Git."""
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
            # -I: a json.py in the checkout must not shadow the standard
            # library, since the hooks run outside the agent sandbox.
            yield [sys.executable, "-I", "-m", "json.tool", path, os.devnull]
        elif path.endswith(".toml"):
            yield [
                sys.executable,
                "-I",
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
    deadline = time.monotonic() + 45
    selected = [["git", "diff", "--cached", "--check", base, "--", *files]] if files else []
    selected.append(["betterleaks", "git", *SCAN, "--pre-commit", "--staged", "."])
    failures = run_commands(root, selected, deadline)
    # Lint what the commit records, not the worktree. The whole index, so
    # relative Markdown links to unchanged files resolve.
    with tempfile.TemporaryDirectory() as snapshot:
        git(root, "checkout-index", "--all", f"--prefix={snapshot}/")
        # Resolved: selected_files() skips paths under a symlink, and macOS
        # temporary directories sit under the /var link.
        snapshot = Path(snapshot).resolve()
        files = selected_files(snapshot, names=[f[2:] for f in files])
        failures += run_commands(snapshot, list(lint_commands(snapshot, files)), deadline)
    return "\n".join(failures)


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


def hook(event, repository_root=None):
    """Handle an agent hook event for the session's repository.

    This repository's project hook files call this. The session's working
    directory selects the checkout, which may be a linked worktree; a session
    that moved into another repository is ignored.
    """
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
        if repository_root and common_dir(root) != common_dir(repository_root):
            return {}
    except (OSError, subprocess.SubprocessError):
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
    try:
        # Uncommitted changes only: the Git pre-commit hook checks commits.
        failure = check(root)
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
                "just lint. Report pre-existing or unavailable checks without modifying "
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
    parser.add_argument("--hook", choices=["stop", "edit"])
    parser.add_argument("--git", choices=["pre-commit"], help="run as this Git hook")
    parser.add_argument(
        "--repository", help="agent hooks: ignore sessions in other repositories"
    )
    parser.add_argument(
        "--tests", action="store_true", help="also run fast behavior tests for code changes"
    )
    args = parser.parse_args()
    if args.hook:
        try:
            output = hook(args.hook, args.repository)
        except (OSError, ValueError, subprocess.SubprocessError) as error:
            output = {"decision": "block", "reason": f"Repository validation unavailable: {error}"}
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
