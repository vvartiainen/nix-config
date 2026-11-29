import os
from pathlib import Path
import re
import socket
import stat
import subprocess
import sys

KITTEN = "/Applications/kitty.app/Contents/MacOS/kitten"
POSITION = re.compile(r"^(?P<path>.+?):(?P<line>\d+)(?::(?P<column>\d+))?$")


def kitty_socket():
    directory = Path.home() / ".local/state/kitty"
    for path in sorted(directory.glob("rc-*"), reverse=True):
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
    return None


def parse(args):
    # T3 launches VSCodium-style editors with `--new-window DIR`,
    # `--goto PATH:LINE[:COLUMN]` or a bare path.
    targets = [arg for arg in args if arg not in ("--new-window", "--goto")]
    if len(targets) != 1:
        raise ValueError("Pass one file or directory.")
    target, line, column = targets[0], None, None
    match = POSITION.match(target)
    if match and not os.path.exists(target):
        target, line, column = match["path"], match["line"], match["column"]
    return Path(target).expanduser().resolve(strict=True), line, column


def main():
    try:
        target, line, column = parse(sys.argv[1:])
    except (OSError, ValueError) as error:
        print(f"t3-open-in-kitty: {error}", file=sys.stderr)
        return 2

    to = kitty_socket()
    if to is None:
        # Kitty's launch actions open directories in Yazi and files in $EDITOR.
        return subprocess.run(["/usr/bin/open", "-a", "kitty", str(target)]).returncode

    command = [KITTEN, "@", "--to", to, "launch", "--type=os-window"]
    if target.is_dir():
        command.append(f"--cwd={target}")
    else:
        position = []
        if line and column:
            position = [f"+call cursor({line}, {column})"]
        elif line:
            position = [f"+{line}"]
        command += [
            f"--cwd={target.parent}",
            "--",
            "zsh",
            "-lic",
            'exec "${EDITOR:-nvim}" "$@"',
            "t3-open-in-kitty",
            *position,
            "--",
            str(target),
        ]
    return subprocess.run(command, stdout=subprocess.DEVNULL).returncode


if __name__ == "__main__":
    raise SystemExit(main())
