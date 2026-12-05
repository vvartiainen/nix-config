"""Print the end of a log file and follow it, like `tail -n 500 -F`.

rex-view starts this as a Rex pane's only program, outside any agent sandbox,
so it does not trust the file's name: the directory must still be the one
rex-view checked, and the file is opened without following symlinks and must
be a regular file owned by the user with no other hard links. Each reopen
after the file is replaced repeats the checks.

Usage: rex-view-follow DIRECTORY NAME
"""

import fcntl
import os
import stat
import sys
import time

LINES = 500
TAIL_BYTES = 1 << 20


def fail(message):
    sys.stderr.write(f"rex-view-follow: {message}\n")
    sys.exit(2)


def open_log(dir_fd, name):
    """Return an open file descriptor, or None while the file is missing."""
    try:
        fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=dir_fd)
    except FileNotFoundError:
        return None
    except OSError as error:
        fail(f"cannot open {name}: {error.strerror}")
    info = os.fstat(fd)
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_uid != os.getuid():
        fail(f"{name} must be a regular file you own with no other links")
    return fd


def main():
    if len(sys.argv) != 3:
        fail("usage: rex-view-follow DIRECTORY NAME")
    directory, name = sys.argv[1:]
    if "/" in name or name in ("", ".", ".."):
        fail(f"bad file name: {name}")
    dir_fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY)
    # F_GETPATH reports where the opened directory really is, so a component
    # swapped for a symlink since rex-view checked it is caught here.
    real = fcntl.fcntl(dir_fd, fcntl.F_GETPATH, bytes(1024)).rstrip(b"\0").decode()
    if real != directory:
        fail(f"{directory} now resolves to {real}")
    out = sys.stdout.buffer
    fd, position, first = None, 0, True
    while True:
        if fd is None:
            fd = open_log(dir_fd, name)
            if fd is not None and first:
                # Start at the last LINES lines, like tail -n.
                position = os.fstat(fd).st_size
                start = max(0, position - TAIL_BYTES)
                lines = os.pread(fd, position - start, start).splitlines(keepends=True)
                out.write(b"".join(lines[1 if start else 0:][-LINES:]))
            elif fd is not None:
                position = 0
            first = first and fd is None
        if fd is not None:
            size = os.fstat(fd).st_size
            if size < position:
                position = 0
            while position < size:
                chunk = os.pread(fd, min(size - position, 65536), position)
                if not chunk:
                    break
                out.write(chunk)
                position += len(chunk)
            out.flush()
            # Follow the name, like tail -F: reopen when the file is replaced.
            try:
                current = os.stat(name, dir_fd=dir_fd, follow_symlinks=False)
                replaced = current.st_ino != os.fstat(fd).st_ino
            except FileNotFoundError:
                replaced = True
            if replaced:
                os.close(fd)
                fd = None
        time.sleep(0.25)


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        sys.exit(0)
