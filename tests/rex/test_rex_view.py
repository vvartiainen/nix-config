"""Check that rex-view opens log views and never drives terminals."""

import json
import os
from pathlib import Path
import select
import subprocess
import sys
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[2]
PROGRAMS = ROOT / "nix/modules/home/programs/rex"
VIEW = PROGRAMS / "rex-view.py"
FOLLOWER = PROGRAMS / "rex-view-follow.py"

# A stand-in Rex server: it keeps sessions in a JSON file, records each call
# and fails on anything it does not expect.
FAKE_REX = r'''
import json, os, sys
state_path, log_path = os.environ["FAKE_REX_STATE"], os.environ["FAKE_REX_LOG"]
state = json.load(open(state_path))
args = sys.argv[1:]
with open(log_path, "a") as log:
    log.write(json.dumps(args) + "\n")
assert args[0] == "--autostart=false", args
args = args[1:]
def blocks(sid):
    return [b for b in state["blocks"] if b["session"] == sid]
def new_block(sid, label, program, ratio=None):
    bid = f"b{len(state['blocks']) + 1}"
    state["blocks"].append({"session": sid, "block_id": bid, "label": label, "program": program, "ratio": ratio})
out = None
match args:
    case ["ls", "--json"]:
        out = {"sessions": state["sessions"]}
    case ["new", label, "--window", _, "--json", "--shell=none", "-c", _, "--", *program]:
        sid = f"s{len(state['sessions']) + 1}"
        state["sessions"].append({"label": label, "session_id": sid})
        new_block(sid, "", program)
        out = {"session_id": sid}
    case ["block", "ls", "-s", sid, "--json"]:
        out = {"blocks": [{"block_id": b["block_id"], "label": b["label"]} for b in blocks(sid)]}
    case ["block", "rename", "-s", sid, bid, label]:
        next(b for b in blocks(sid) if b["block_id"] == bid)["label"] = label
    case ["split", "-s", sid, "-b", _, _, "--label", label, "--focus=false", *rest]:
        ratio = int(rest.pop(0).split("=")[1]) if rest[0].startswith("--ratio=") else None
        assert rest[:3] == ["--shell=none", "-c", rest[2]], rest
        new_block(sid, label, rest[4:], ratio)
    case ["client", "ls", "--json"]:
        out = {"clients": state["clients"]}
    case ["-C", _, "do", "session.select", _]:
        pass
    case ["capture", "-s", _, "-b", bid, "--trim", fmt]:
        sys.stdout.write(f"screen of {bid} {fmt}\n")
    case ["session", "kill", sid]:
        state["sessions"] = [s for s in state["sessions"] if s["session_id"] != sid]
    case ["block", "close", "-s", _, bid]:
        state["blocks"] = [b for b in state["blocks"] if b["block_id"] != bid]
    case _:
        sys.exit(9)
json.dump(state, open(state_path, "w"))
if out is not None:
    print(json.dumps(out))
'''

READS = {("ls",), ("block", "ls"), ("client", "ls")}

# Run rex-view with its fixed spool moved to a scratch directory.
RUNNER = """
import importlib.util, sys
spec = importlib.util.spec_from_file_location("rex_view", sys.argv[1])
view = importlib.util.module_from_spec(spec)
spec.loader.exec_module(view)
view.SPOOL = sys.argv[2]
try:
    sys.exit(view.main(sys.argv[3:]))
except view.Refused as error:
    sys.stderr.write(f"rex-view: {error}\\n")
    sys.exit(2)
"""


def is_read(call):
    return tuple(call[:1]) in READS or tuple(call[:2]) in READS


@unittest.skipUnless(
    sys.platform == "darwin", "macOS: Rex app spool in /private/tmp, fcntl.F_GETPATH"
)
class RexViewTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.tmp = Path(os.path.realpath(scratch.name))
        self.spool = self.tmp / "spool"
        self.rex = self.tmp / "rex"
        self.rex.write_text(f"#!{sys.executable}\n{FAKE_REX}")
        self.rex.chmod(0o755)
        self.state = self.tmp / "state.json"
        self.calls = self.tmp / "calls.jsonl"
        self.set_state(sessions=[{"label": "work", "session_id": "w1"}],
                       blocks=[{"session": "w1", "block_id": "w1b", "label": "shell", "program": []}],
                       clients=[{"client_id": "cli1", "info": {"kind": "cli"}},
                                {"client_id": "client:app-1", "info": {"kind": "app"}}])
        # No REX_BLOCK or REX_SESSION, as from an unrelated worktree; the
        # server and client variables must not reach rex.
        env = {k: v for k, v in os.environ.items() if not k.startswith("REX_")}
        self.env = dict(env, FAKE_REX_STATE=str(self.state), FAKE_REX_LOG=str(self.calls),
                        REX_SERVER="ssh://elsewhere", REX_CLIENT="app1")

    def set_state(self, **state):
        self.state.write_text(json.dumps(state))

    def view(self, *args):
        return subprocess.run(
            [sys.executable, "-I", "-c", RUNNER, str(VIEW), str(self.spool),
             str(self.rex), sys.executable, str(FOLLOWER), *args],
            env=self.env, capture_output=True, text=True, cwd=ROOT.parent,
        )

    def ok(self, *args):
        result = self.view(*args)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def recorded(self):
        if not self.calls.exists():
            return []
        return [json.loads(line)[1:] for line in self.calls.read_text().splitlines()]

    def session_blocks(self, label):
        state = json.loads(self.state.read_text())
        sid = next(s["session_id"] for s in state["sessions"] if s["label"] == label)
        return [b for b in state["blocks"] if b["session"] == sid]

    def test_help_does_not_contact_rex(self):
        self.assertIn("rex-view open SESSION LABEL FILE", self.ok("--help"))
        self.assertEqual(self.recorded(), [])

    def test_open_follow_save_close(self):
        log = self.spool / "main.log"
        self.assertEqual(self.ok("open", "agent-demo", "log", str(log)).strip(), str(log))
        self.assertTrue(log.is_file())
        self.assertEqual(self.spool.stat().st_mode & 0o777, 0o700)
        self.ok("open", "agent-demo", "log", "main.log")
        self.ok("follow", "agent-demo", "worker-1", "worker-1.log")
        self.ok("follow", "agent-demo", "worker-2", str(self.spool / "worker-2.log"),
                "--split", "right", "--of", "log")
        blocks = self.session_blocks("agent-demo")
        self.assertEqual([b["label"] for b in blocks], ["log", "worker-1", "worker-2"])
        # Each pane runs only the follower, directly, on the checked file.
        self.assertEqual(blocks[0]["program"],
                         [sys.executable, "-I", str(FOLLOWER), str(self.spool), "main.log"])

        out = self.spool / "saved"
        out.mkdir()
        # An existing symlink is replaced, not followed.
        (out / "log.txt").symlink_to("/etc/hosts")
        saved = self.ok("save", "agent-demo", str(out)).split()
        self.assertEqual(saved, [str(out / f"{label}.txt") for label in ("log", "worker-1", "worker-2")])
        self.assertFalse((out / "log.txt").is_symlink())
        self.assertEqual((out / "log.txt").read_text(), "screen of b2 --format=text\n")
        self.ok("save", "agent-demo", "html", "--format=html")
        self.assertTrue((self.spool / "html/worker-2.html").is_file())

        self.ok("close", "agent-demo", "worker-2")
        self.assertEqual(len(self.session_blocks("agent-demo")), 2)
        self.ok("close", "agent-demo")

        calls = self.recorded()
        self.assertEqual([c[0] for c in calls if not is_read(c)],
                         ["new", "block", "-C", "-C", "split", "split", "capture", "capture", "capture",
                          "capture", "capture", "capture", "block", "session"])
        for call in calls:
            self.assertFalse({"send", "send-key", "run", "-S", "--server"} & set(call), call)
            if "do" in call:
                self.assertEqual(call, ["-C", "client:app-1", "do", "session.select", "session_id=s2"])
            if "--" in call:
                self.assertEqual(call[call.index("--") + 1:][:3], [sys.executable, "-I", str(FOLLOWER)])

    def test_open_replaces_a_session_whose_panes_all_closed(self):
        self.ok("open", "agent-demo", "one", "one.log")
        self.ok("close", "agent-demo", "one")
        self.assertEqual(self.session_blocks("agent-demo"), [])
        self.ok("open", "agent-demo", "two", "two.log")
        self.assertEqual([b["label"] for b in self.session_blocks("agent-demo")], ["two"])
        self.assertEqual([c[0] for c in self.recorded() if c[0] == "session"], ["session"])
        # follow cannot split an empty session and says so.
        self.ok("close", "agent-demo", "two")
        result = self.view("follow", "agent-demo", "x", "x.log")
        self.assertEqual(result.returncode, 2)
        self.assertIn("no pane to split", result.stderr)

    def test_open_without_showing_the_session(self):
        self.ok("open", "agent-demo", "top", "top.log", "--show", "no")
        self.ok("open", "agent-demo", "top", "top.log", "--show=no")
        self.assertFalse([c for c in self.recorded() if "do" in c])
        self.ok("open", "agent-demo", "top", "top.log")
        self.assertEqual([c for c in self.recorded() if "do" in c],
                         [["-C", "client:app-1", "do", "session.select", "session_id=s2"]])
        self.assertEqual(self.view("open", "agent-demo", "top", "top.log", "--show=maybe").returncode, 2)

    def test_follow_ratio_and_direction(self):
        self.ok("open", "agent-demo", "top", "top.log")
        self.ok("follow", "agent-demo", "main", "main.log", "--of", "top", "--split", "below", "--ratio", "85")
        self.ok("follow", "agent-demo", "side", "side.log", "--of=main", "--split=above", "--ratio=15")
        splits = [c for c in self.recorded() if c[0] == "split"]
        self.assertEqual([c[5] for c in splits], ["--split=below", "--split=above"])
        self.assertEqual([b["label"] for b in self.session_blocks("agent-demo")], ["top", "main", "side"])
        self.assertEqual([b["ratio"] for b in self.session_blocks("agent-demo")], [None, 85, 15])
        for bad in ("9", "91", "x", "50.5", "-5", "", "٥٠"):
            with self.subTest(ratio=bad):
                result = self.view("follow", "agent-demo", "bad", "bad.log", f"--ratio={bad}")
                self.assertEqual(result.returncode, 2)
                self.assertIn("rex-view:", result.stderr)
        self.assertEqual(len(self.session_blocks("agent-demo")), 3)

    def test_refusals_change_nothing(self):
        # An agent-* session exists, so the checks, not lookup, refuse below.
        self.set_state(sessions=[{"label": "agent-x", "session_id": "x1"}, {"label": "work", "session_id": "w1"}],
                       blocks=[{"session": "x1", "block_id": "x1b", "label": "log", "program": []}],
                       clients=[])
        self.spool.mkdir(mode=0o700)
        (self.spool / "link.log").symlink_to("/etc/hosts")
        (self.tmp / "a.log").write_text("")
        os.link(self.tmp / "a.log", self.spool / "b.log")
        for args in [
            ["open", "agent-x", "log", str(self.tmp / "outside.log")],
            ["open", "agent-x", "log", str(self.spool / "sub/x.log")],
            ["open", "agent-x", "log", "link.log"],
            ["open", "agent-x", "log", "b.log"],
            ["open", "work", "log", "ok.log"],
            ["close", "work"],
            ["open", "agent-x", "log", "ok.log", "extra"],
            ["follow", "agent-x", "w", "ok.log", "--shell=zsh"],
            ["open", "agent-x", "log", "ok.log", "-S", "host"],
            ["open", "agent-x", "log", "ok.log", "--server=ssh://host"],
            ["save", "agent-x", str(self.tmp / "out")],
        ]:
            with self.subTest(args=args):
                result = self.view(*args)
                self.assertEqual(result.returncode, 2, result.stdout)
                self.assertIn("rex-view:", result.stderr)
        self.assertFalse((self.tmp / "outside.log").exists())
        self.assertFalse((self.tmp / "out").exists())
        for call in self.recorded():
            self.assertTrue(is_read(call), call)

    def test_refuses_a_spool_that_is_a_symlink_or_open_to_others(self):
        target = self.tmp / "elsewhere"
        target.mkdir(mode=0o700)
        self.spool.symlink_to(target)
        self.assertEqual(self.view("open", "agent-x", "log", "x.log").returncode, 2)
        self.spool.unlink()
        self.spool.mkdir(mode=0o755)
        self.assertEqual(self.view("open", "agent-x", "log", "x.log").returncode, 2)
        self.assertEqual(list(target.iterdir()) + list(self.spool.iterdir()), [])

    def test_unexpected_app_client_id_is_not_passed_to_do(self):
        self.set_state(sessions=[], blocks=[], clients=[{"client_id": "x do evil", "info": {"kind": "app"}}])
        result = self.view("open", "agent-x", "log", "x.log")
        self.assertEqual(result.returncode, 2)
        self.assertFalse([c for c in self.recorded() if "do" in c])


@unittest.skipUnless(
    sys.platform == "darwin", "macOS: Rex app spool in /private/tmp, fcntl.F_GETPATH"
)
class FollowerTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.dir = Path(os.path.realpath(scratch.name))

    def start(self, name="x.log"):
        process = subprocess.Popen([sys.executable, "-I", str(FOLLOWER), str(self.dir), name],
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.addCleanup(lambda: (process.kill(), process.wait(), process.stdout.close(), process.stderr.close()))
        return process

    def read_until(self, process, text, timeout=5):
        data, deadline = b"", time.monotonic() + timeout
        while text not in data and time.monotonic() < deadline:
            if select.select([process.stdout], [], [], 0.1)[0]:
                chunk = os.read(process.stdout.fileno(), 4096)
                if not chunk:
                    break
                data += chunk
        return data

    def test_prints_tail_and_follows_appends_and_replacements(self):
        log = self.dir / "x.log"
        log.write_text("".join(f"line {i}\n" for i in range(600)))
        process = self.start()
        out = self.read_until(process, b"line 599\n")
        self.assertTrue(out.startswith(b"line 100\n"), out[:20])
        with log.open("a") as file:
            file.write("appended\n")
        self.assertIn(b"appended", self.read_until(process, b"appended"))
        replacement = self.dir / "new"
        replacement.write_text("rotated\n")
        replacement.rename(log)
        self.assertIn(b"rotated", self.read_until(process, b"rotated"))

    def test_stops_when_the_file_becomes_a_symlink_or_hard_link(self):
        for swap in ("symlink", "hardlink"):
            with self.subTest(swap=swap):
                log = self.dir / "x.log"
                log.write_text("start\n")
                process = self.start()
                self.read_until(process, b"start")
                log.unlink()
                if swap == "symlink":
                    log.symlink_to("/etc/hosts")
                else:
                    other = self.dir / f"other-{swap}"
                    other.write_text("secret\n")
                    os.link(other, log)
                self.assertEqual(process.wait(timeout=5), 2)
                self.assertIn(b"rex-view-follow:", process.stderr.read())
                self.assertNotIn(b"secret", self.read_until(process, b"secret", timeout=0.5))
                log.unlink()

    def test_refuses_a_directory_that_resolves_elsewhere(self):
        link = self.dir / "link"
        link.symlink_to(self.dir)
        process = subprocess.run([sys.executable, "-I", str(FOLLOWER), str(link), "x.log"],
                                 capture_output=True, timeout=5)
        self.assertEqual(process.returncode, 2)


if __name__ == "__main__":
    unittest.main()
