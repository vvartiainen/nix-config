import argparse
import os
from pathlib import Path
import socket
import stat
import subprocess
import sys
import tempfile


def kitty_target():
    directory = Path.home() / ".local/state/kitty"
    sockets = sorted(directory.glob("rc-*"), reverse=True)
    current = os.environ.get("KITTY_LISTEN_ON", "").removeprefix("unix:")
    if Path(current) in sockets:
        sockets.remove(Path(current))
        sockets.insert(0, Path(current))

    for path in sockets:
        try:
            info = path.lstat()
            if not stat.S_ISSOCK(info.st_mode) or info.st_uid != os.getuid():
                continue
            with socket.socket(socket.AF_UNIX) as connection:
                connection.settimeout(0.25)
                connection.connect(str(path))
            return f"unix:{path}"
        except OSError:
            continue
    raise ValueError("Cannot reach Kitty. Open Kitty and check the client's Kitty permissions.")


def launch(worktree, base, git, lazygit, config, delta_renderer, delta):
    kitten = next(
        (
            path
            for path in (
                "/opt/homebrew/bin/kitten",
                "/Applications/kitty.app/Contents/MacOS/kitten",
                "/usr/local/bin/kitten",
            )
            if os.access(path, os.X_OK)
        ),
        None,
    )
    if kitten is None:
        raise ValueError("Kitty's kitten executable was not found.")

    title = f"Review · {worktree.name}"
    if base:
        title += f" · W to compare with {base}"
    title = "".join(char if char.isprintable() else "?" for char in title)
    command = [
        kitten,
        "@",
        "--to",
        kitty_target(),
        "launch",
        "--type=os-window",
        "--cwd=/",
        "--title",
        title,
        "--",
        sys.executable,
        "-I",
        __file__,
        str(git),
        str(lazygit),
        str(config),
        str(delta_renderer),
        str(delta),
        "--view",
        str(worktree),
    ]
    if base:
        command.append(f"--base={base}")
    return subprocess.run(command, cwd="/", check=False).returncode


def review_environment(scratch, git):
    env = {
        key: os.environ[key]
        for key in ("TERM", "TERMINFO", "TERMINFO_DIRS", "COLORTERM", "LANG", "LC_ALL", "LC_CTYPE")
        if key in os.environ
    }
    env.update(
        HOME=str(scratch),
        XDG_CONFIG_HOME=str(scratch),
        XDG_STATE_HOME=str(scratch),
        XDG_CACHE_HOME=str(scratch),
        TMPDIR=str(scratch),
        PATH=str(git.parent),
        # LazyGit's superproject probe makes Git invoke itself. Keep that
        # invocation on the same executable path allowed by the sandbox.
        GIT_EXEC_PATH=str(git.parent),
        GIT_CONFIG_NOSYSTEM="1",
        GIT_ATTR_NOSYSTEM="1",
        GIT_OPTIONAL_LOCKS="0",
        GIT_CONFIG_COUNT="2",
        GIT_CONFIG_KEY_0="core.fsmonitor",
        GIT_CONFIG_VALUE_0="false",
        GIT_CONFIG_KEY_1="core.hooksPath",
        GIT_CONFIG_VALUE_1="/dev/null",
    )
    return env


def sandbox_command(scratch, git, lazygit, delta_renderer, delta):
    return [
        "/usr/bin/sandbox-exec",
        "-p",
        """
(version 1)
(allow default)
(deny network*)
(deny process-exec
    (require-not
        (require-any (literal (param "git")) (literal (param "lazygit"))
                     (literal (param "delta-renderer")) (literal (param "delta")))))
; LazyGit gives the diff renderer a separate pseudoterminal.
(deny file-write*
    (require-not
        (require-any (subpath (param "scratch")) (literal (param "terminal"))
                     (literal "/dev/tty") (literal "/dev/null") (literal "/dev/ptmx")
                     (regex #"^/dev/ttys[0-9]+$"))))
""",
        "-D",
        f"git={git}",
        "-D",
        f"lazygit={lazygit}",
        "-D",
        f"delta-renderer={delta_renderer}",
        "-D",
        f"delta={delta}",
        "-D",
        f"scratch={scratch}",
        "-D",
        f"terminal={os.ttyname(sys.stdin.fileno())}",
    ]


def review(worktree, base, git, lazygit, config, delta_renderer, delta):
    # LazyGit can load repo-specific configuration in addition to our config.
    # Keep it and the Git processes it starts inside the same restriction.
    os.chdir(worktree)
    with tempfile.TemporaryDirectory(prefix="agents-review-", dir="/private/tmp") as temp:
        scratch = Path(temp).resolve()
        env = review_environment(scratch, git)
        sandbox = sandbox_command(scratch, git, lazygit, delta_renderer, delta)

        def git_output(*args):
            result = subprocess.run(
                [*sandbox, git, *args], cwd=worktree, env=env, capture_output=True, check=False
            )
            if result.returncode:
                detail = result.stderr.decode(errors="replace").strip()
                raise ValueError(f"Git review inspection failed. {detail}")
            return result.stdout

        root = git_output("rev-parse", "--show-toplevel")
        if Path(os.fsdecode(root.removesuffix(b"\n"))).resolve() != worktree:
            raise ValueError("Git resolved a different checkout root.")
        if base:
            git_output("rev-parse", "--verify", "--end-of-options", base + "^{commit}")

        dirty = git_output("status", "--porcelain=v1", "-z", "--untracked-files=normal")
        result = subprocess.run(
            [
                *sandbox,
                lazygit,
                "--use-config-file",
                config,
                *([] if dirty else ["log"]),
            ],
            cwd=worktree,
            env=env,
            check=False,
        )
        if result.returncode:
            raise ValueError(f"LazyGit exited with status {result.returncode}.")


def main():
    git, lazygit, config, delta_renderer, delta = (Path(path).resolve() for path in sys.argv[1:6])
    parser = argparse.ArgumentParser(description="Open a local Git checkout for review in Kitty.")
    parser.add_argument("worktree", type=Path, help="root of the task's local Git checkout")
    parser.add_argument("--base", help="task's starting commit or ref")
    parser.add_argument("--view", action="store_true", help=argparse.SUPPRESS)
    args = parser.parse_args(sys.argv[6:])
    try:
        worktree = args.worktree.resolve(strict=True)
        if not worktree.is_dir() or not (worktree / ".git").exists():
            raise ValueError("Pass the root of a local Git checkout.")
        if args.view:
            review(worktree, args.base, git, lazygit, config, delta_renderer, delta)
        else:
            return launch(worktree, args.base, git, lazygit, config, delta_renderer, delta)
    except (OSError, ValueError) as error:
        print(f"agents-review-worktree: {error}", file=sys.stderr)
        if args.view and sys.stdin.isatty():
            try:
                input("Press Enter to close the review window.")
            except (EOFError, KeyboardInterrupt):
                pass
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
