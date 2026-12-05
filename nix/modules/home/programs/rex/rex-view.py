"""Open Rex views that follow agent log files, without driving terminals.

Agent policies run this wrapper outside the sandbox without a prompt. It only
touches sessions labelled agent-*, adds panes whose only program is the log
follower, shows those sessions in the Rex app, saves their panes and closes
them. It never types into a terminal, runs a caller-chosen program or passes
caller arguments through to rex. Log files and saved output live in one
spool directory, /private/tmp/agent-rex-view-<uid>: FILE is a file directly in
it and OUT_DIR a directory directly in it, given by name or full path.

  rex-view open SESSION LABEL FILE [--show yes|no]
      create session SESSION (agent-*) whose first pane LABEL follows FILE,
      or add pane LABEL to it, then show the session in the Rex app (not with
      --show no: the app resets a pane ratio set after it shows a session, so
      open without showing, follow --ratio, then open again to show it); a
      session left with no pane is replaced by a new one
  rex-view follow SESSION LABEL FILE [--split right|below|above|left]
                  [--of LABEL] [--ratio PCT]
      add pane LABEL following FILE, split from pane --of (default: the
      newest pane, alternating right and below), giving it PCT percent
      (10-90, default 50) of the split; an existing LABEL is kept
  rex-view save SESSION OUT_DIR [--format text|html]
      write each pane to OUT_DIR/<label>.<txt|html> and print the paths
  rex-view close SESSION [LABEL]
      close pane LABEL, or the whole session

Invoked as: python3 -I rex-view.py REX PYTHON FOLLOWER ARGS...
"""

import fcntl
import json
import os
import re
import stat
import subprocess
import sys

SESSION = re.compile(r"agent-[A-Za-z0-9._-]{1,60}")
LABEL = re.compile(r"[A-Za-z0-9_][A-Za-z0-9._-]{0,59}")
CLIENT = re.compile(r"[A-Za-z0-9_:-]{1,128}")  # Rex app ids look like client:<uuid>
NAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9._-]{0,127}")
# The only directory rex-view reads logs from and saves to. Every agent
# sandbox may write /private/tmp, and this directory holds nothing else, so a
# pane can show only what an agent could already read.
SPOOL = f"/private/tmp/agent-rex-view-{os.getuid()}"


class Refused(Exception):
    pass


def usage():
    raise Refused("usage:\n" + __doc__.split("\n\n")[2])


class Rex:
    def __init__(self, exe, python, follower):
        self.exe, self.python, self.follower = exe, python, follower
        # REX_* variables select another server, client, config or target.
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("REX_")}

    def __call__(self, *args, capture=True):
        # --autostart=false: never start a server outside the sandbox.
        result = subprocess.run(
            [self.exe, "--autostart=false", *args], env=self.env, text=True,
            stdout=subprocess.PIPE if capture else subprocess.DEVNULL,
        )
        if result.returncode:
            raise Refused(f"rex {args[0]} failed with status {result.returncode}")
        return result.stdout

    def json(self, *args):
        return json.loads(self(*args))

    def session(self, label, required=True):
        for session in self.json("ls", "--json").get("sessions", []):
            if session.get("label") == label:
                return session["session_id"]
        if required:
            raise Refused(f"no session {label}")
        return None

    def panes(self, session_id):
        return [(b["block_id"], b.get("label") or "")
                for b in self.json("block", "ls", "-s", session_id, "--json").get("blocks", [])]

    def program(self, log):
        directory, name = log
        return ["--shell=none", "-c", directory, "--", self.python, "-I", self.follower, directory, name]


def open_spool():
    """Create the spool if missing and open it, refusing anything unexpected."""
    try:
        os.mkdir(SPOOL, 0o700)
    except FileExistsError:
        pass
    info = os.lstat(SPOOL)
    if (not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid()
            or stat.S_IMODE(info.st_mode) != 0o700):
        raise Refused(f"{SPOOL} must be a directory you own with mode 0700")
    fd = os.open(SPOOL, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    real = fcntl.fcntl(fd, fcntl.F_GETPATH, bytes(1024)).rstrip(b"\0").decode()
    if real != SPOOL:
        os.close(fd)
        raise Refused(f"{SPOOL} resolves to {real}")
    return fd


def spool_name(path):
    """Return the name of PATH, a plain name or a path directly in the spool."""
    if "/" in path:
        directory, path = os.path.split(os.path.abspath(path))
        if directory not in (SPOOL, SPOOL.removeprefix("/private")):
            raise Refused(f"{directory}/{path} is not directly in {SPOOL}")
    if not NAME.fullmatch(path):
        raise Refused(f"bad name: {path}")
    return path


def log_file(path):
    """Check FILE in the spool, creating it if missing, and return its name."""
    name = spool_name(path)
    spool = open_spool()
    try:
        try:
            fd = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=spool)
        except FileNotFoundError:
            fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=spool)
        except OSError as error:
            raise Refused(f"{path}: {error.strerror}") from None
        info = os.fstat(fd)
        os.close(fd)
    finally:
        os.close(spool)
    if not stat.S_ISREG(info.st_mode) or info.st_nlink != 1 or info.st_uid != os.getuid():
        raise Refused(f"{path} must be a regular file you own with no other links")
    return SPOOL, name


def session_label(value):
    if not SESSION.fullmatch(value):
        raise Refused(f"session must be agent-[A-Za-z0-9._-]: {value}")
    return value


def pane_label(value):
    if not LABEL.fullmatch(value):
        raise Refused(f"bad pane label: {value}")
    return value


def options(args, allowed):
    """Split ARGS into positionals and the allowed --name VALUE options."""
    positional, values, args = [], {}, list(args)
    while args:
        arg = args.pop(0)
        name, eq, value = arg.partition("=")
        if name in allowed:
            if not eq:
                if not args:
                    usage()
                value = args.pop(0)
            if name in values or (allowed[name] is not None and value not in allowed[name]):
                raise Refused(f"bad {name}: {value}")
            values[name] = value
        elif arg.startswith("-"):
            raise Refused(f"{arg} is not accepted")
        else:
            positional.append(arg)
    return positional, values


def add_pane(rex, session_id, label, log, split=None, of=None, ratio=None, panes=None):
    if panes is None:
        panes = rex.panes(session_id)
    if any(existing == label for _, existing in panes):
        return
    if not panes:
        raise Refused("the session has no pane to split")
    anchors = [block for block, existing in panes if of is None or existing == of]
    if not anchors:
        raise Refused(f"no pane {of}")
    anchor = anchors[-1] if of is None else anchors[0]
    split = split or ("right" if len(panes) % 2 else "below")
    rex("split", "-s", session_id, "-b", anchor, f"--split={split}", "--label", label,
        "--focus=false", *([f"--ratio={ratio}"] if ratio else []), *rex.program(log), capture=False)


def show(rex, session_id):
    clients = rex.json("client", "ls", "--json").get("clients", [])
    apps = [c.get("client_id", "") for c in clients if (c.get("info") or {}).get("kind") == "app"]
    if not apps:
        return
    if not CLIENT.fullmatch(apps[0]):
        raise Refused(f"unexpected client id: {apps[0]}")
    # The one client action this wrapper performs.
    rex("-C", apps[0], "do", "session.select", f"session_id={session_id}", capture=False)


def cmd_open(rex, args):
    positional, values = options(args, {"--show": ("yes", "no")})
    if len(positional) != 3:
        usage()
    session, label = session_label(positional[0]), pane_label(positional[1])
    log = log_file(positional[2])
    session_id = rex.session(session, required=False)
    panes = rex.panes(session_id) if session_id else []
    if session_id and not panes:
        # Rex keeps a session after its last pane closes, but nothing can be
        # split from it, so replace it.
        rex("session", "kill", session_id, capture=False)
        session_id = None
    if session_id is None:
        session_id = rex.json("new", session, "--window", "Logs", "--json", *rex.program(log))["session_id"]
        rex("block", "rename", "-s", session_id, rex.panes(session_id)[0][0], label, capture=False)
    else:
        add_pane(rex, session_id, label, log, panes=panes)
    if values.get("--show") != "no":
        show(rex, session_id)
    print(os.path.join(*log))


def cmd_follow(rex, args):
    positional, values = options(
        args, {"--split": ("right", "below", "above", "left"), "--of": None, "--ratio": None})
    if len(positional) != 3:
        usage()
    session, label = session_label(positional[0]), pane_label(positional[1])
    of = values.get("--of")
    if of is not None:
        pane_label(of)
    ratio = values.get("--ratio")
    if ratio is not None and not (ratio.isascii() and ratio.isdigit() and 10 <= int(ratio) <= 90):
        raise Refused(f"--ratio must be an integer from 10 to 90: {ratio}")
    log = log_file(positional[2])
    add_pane(rex, rex.session(session), label, log, values.get("--split"), of, ratio and int(ratio))
    print(os.path.join(*log))


def cmd_save(rex, args):
    positional, values = options(args, {"--format": ("text", "html")})
    if len(positional) != 2:
        usage()
    session_id = rex.session(session_label(positional[0]))
    fmt = values.get("--format", "text")
    out = spool_name(positional[1])
    spool = open_spool()
    try:
        try:
            os.mkdir(out, 0o700, dir_fd=spool)
        except FileExistsError:
            pass
        dir_fd = os.open(out, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=spool)
    except OSError as error:
        raise Refused(f"{out}: {error.strerror}") from None
    finally:
        os.close(spool)
    if os.fstat(dir_fd).st_uid != os.getuid():
        os.close(dir_fd)
        raise Refused(f"{out} must be a directory you own")
    out = os.path.join(SPOOL, out)
    try:
        for block, label in rex.panes(session_id):
            name = re.sub(r"[^A-Za-z0-9._-]", "_", label or block).lstrip(".") or block
            name += ".html" if fmt == "html" else ".txt"
            text = rex("capture", "-s", session_id, "-b", block, "--trim", f"--format={fmt}")
            # Replace rather than follow whatever is already at that name.
            try:
                os.unlink(name, dir_fd=dir_fd)
            except FileNotFoundError:
                pass
            fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600, dir_fd=dir_fd)
            with os.fdopen(fd, "w") as file:
                file.write(text)
            print(os.path.join(out, name))
    finally:
        os.close(dir_fd)
    sys.stderr.write("rex-view: check these files for secrets before sharing them\n")


def cmd_close(rex, args):
    positional, _ = options(args, {})
    if len(positional) not in (1, 2):
        usage()
    session_id = rex.session(session_label(positional[0]))
    if len(positional) == 1:
        rex("session", "kill", session_id, capture=False)
        return
    label = pane_label(positional[1])
    blocks = [block for block, existing in rex.panes(session_id) if existing == label]
    if blocks:
        rex("block", "close", "-s", session_id, blocks[0], capture=False)


COMMANDS = {"open": cmd_open, "follow": cmd_follow, "save": cmd_save, "close": cmd_close}


def main(argv):
    if len(argv) == 4 and argv[3] in ("-h", "--help"):
        print(__doc__.split("\n\n")[2])
        return 0
    if len(argv) < 4 or argv[3] not in COMMANDS:
        usage()
    COMMANDS[argv[3]](Rex(*argv[:3]), argv[4:])
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except Refused as error:
        sys.stderr.write(f"rex-view: {error}\n")
        sys.exit(2)
