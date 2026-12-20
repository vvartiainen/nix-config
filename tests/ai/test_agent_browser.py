"""Exercise the agent browser broker without npm, the network or a real sandbox."""

from concurrent.futures import ThreadPoolExecutor
import http.client
import json
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import sys
import tempfile
import time
import unittest


ROOT = Path(__file__).resolve().parents[2]
BROKER = ROOT / "nix/modules/home/programs/ai/agent-browser/agent-browser.py"

FAKE_NODE = """#!@PYTHON@
import json
import os
import socket
import sys
import time

LOG = @LOG@
CONTROL = @CONTROL@
args = sys.argv[1:]


def record(kind, **extra):
    entry = {"kind": kind, "args": args, "pid": os.getpid(), **extra}
    with open(LOG, "a", encoding="utf-8") as handle:
        handle.write(json.dumps(entry) + "\\n")


def fail_once(name):
    marker = os.path.join(CONTROL, name)
    if os.path.exists(marker):
        os.remove(marker)
        return True
    return False


if args and os.path.basename(args[0]) == "npm-cli.js":
    version = next(arg.split("@", 1)[1] for arg in args if arg.startswith("playwright@"))
    slow = os.path.join(CONTROL, "slow-version")
    if os.path.exists(slow) and open(slow, encoding="utf-8").read().strip() == version:
        open(os.path.join(CONTROL, "slow-started"), "w", encoding="utf-8").close()
        deadline = time.time() + 10
        while not os.path.exists(os.path.join(CONTROL, "slow-release")) and time.time() < deadline:
            time.sleep(0.05)
    if fail_once("fail-npm"):
        record("npm-failed")
        sys.exit(1)
    prefix = args[args.index("--prefix") + 1]
    cli = os.path.join(prefix, "node_modules", "playwright", "cli.js")
    os.makedirs(os.path.dirname(cli), exist_ok=True)
    with open(cli, "w", encoding="utf-8") as handle:
        handle.write("// fake\\n")
    record("npm-install", version=version)
    sys.exit(0)
if len(args) >= 2 and args[1] == "install":
    if fail_once("fail-browser"):
        record("browser-failed")
        sys.exit(1)
    record("browser-install")
    sys.exit(0)
if len(args) >= 2 and args[1] == "run-server":
    port = int(args[args.index("--port") + 1])
    host = args[args.index("--host") + 1]
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listener.bind((host, port))
    listener.listen()
    record("run-server", port=port, host=host)
    while True:
        connection, _ = listener.accept()
        connection.close()
else:
    record("unknown")
    sys.exit(2)
"""


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.bind(("127.0.0.1", 0))
        return listener.getsockname()[1]


class AgentBrowserTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name).resolve()
        self.control = self.root / "control"
        self.control.mkdir()
        self.state = self.root / "state"
        self.log = self.root / "calls.jsonl"
        self.fake = self.root / "fake-sandboxed-node"
        self.fake.write_text(
            FAKE_NODE.replace("@PYTHON@", sys.executable)
            .replace("@LOG@", json.dumps(str(self.log)))
            .replace("@CONTROL@", json.dumps(str(self.control)))
        )
        self.fake.chmod(0o755)
        self.npm_cli = self.root / "npm-cli.js"
        self.npm_cli.write_text("// fake npm\n")
        # Unblock any slow fake install still waiting when a test ends.
        self.addCleanup(lambda: (self.control / "slow-release").write_text(""))
        self.processes = []

    def start_broker(self, max_versions=8):
        port = free_port()
        process = subprocess.Popen(
            [
                sys.executable,
                "-I",
                str(BROKER),
                "--port",
                str(port),
                "--state-dir",
                str(self.state),
                "--sandboxed-node",
                str(self.fake),
                "--npm-cli",
                str(self.npm_cli),
                "--max-versions",
                str(max_versions),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        self.processes.append(process)
        self.addCleanup(self.stop_process, process)
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            if process.poll() is not None:
                self.fail(f"broker exited early: {process.stderr.read()}")
            try:
                status, _, body = self.request(port, "/healthz")
                if status == 200 and "ok" in body:
                    return port, process
            except OSError:
                pass
            time.sleep(0.05)
        self.fail("broker did not answer /healthz")

    def stop_process(self, process):
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
        if process.stdout:
            process.stdout.close()
        if process.stderr:
            process.stderr.close()

    def request(self, port, path="/", user_agent=None, method="GET"):
        connection = http.client.HTTPConnection("127.0.0.1", port, timeout=30)
        headers = {}
        if user_agent is not None:
            headers["User-Agent"] = user_agent
        try:
            connection.request(method, path, headers=headers)
            response = connection.getresponse()
            body = response.read().decode()
            return response.status, response.getheader("Location"), body
        finally:
            connection.close()

    def records(self):
        if not self.log.exists():
            return []
        return [
            json.loads(line) for line in self.log.read_text(encoding="utf-8").splitlines() if line
        ]

    def kinds(self):
        return [record["kind"] for record in self.records()]

    def wait_for_file(self, name):
        path = self.control / name
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            if path.exists():
                return
            time.sleep(0.02)
        self.fail(f"fake node did not create {name}")

    def wait_for_port_closed(self, port):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as client:
                client.settimeout(0.25)
                if client.connect_ex(("127.0.0.1", port)) != 0:
                    return
            time.sleep(0.02)
        self.fail(f"process on port {port} stayed alive")

    def wait_for_exit(self, pid):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                return
            time.sleep(0.05)
        self.fail(f"process {pid} stayed alive")

    def test_redirect_preserves_path_and_query(self):
        port, _ = self.start_broker()
        status, location, _ = self.request(
            port, "/ws?session=abc&x=1", "Playwright/1.55.0 (x64; macOS 15.0)"
        )
        self.assertEqual(status, 307)
        match = re.fullmatch(r"ws://127\.0\.0\.1:(\d+)/ws\?session=abc&x=1", location)
        self.assertIsNotNone(match, location)
        backend = int(match.group(1))
        self.assertNotEqual(backend, port)
        records = self.records()
        self.assertEqual(self.kinds(), ["npm-install", "browser-install", "run-server"])
        npm = records[0]["args"]
        self.assertIn("playwright@1.55.0", npm)
        self.assertEqual(npm[npm.index("--prefix") + 1], str(self.state / "1.55.0"))
        cli = str(self.state / "1.55.0/node_modules/playwright/cli.js")
        self.assertEqual(records[1]["args"][0], cli)
        self.assertEqual(records[1]["args"][1:], ["install", "chromium"])
        self.assertEqual(records[2]["args"][0], cli)
        self.assertEqual(records[2]["args"][1:3], ["run-server", "--port"])
        self.assertEqual(records[2]["port"], backend)
        self.assertEqual(records[2]["host"], "127.0.0.1")

    def test_second_request_reuses_backend(self):
        port, _ = self.start_broker()
        user_agent = "Playwright/1.55.0 (x64; macOS 15.0)"
        first = self.request(port, "/ws", user_agent)
        second = self.request(port, "/ws", user_agent)
        self.assertEqual(first[0], 307)
        self.assertEqual(second[0], 307)
        self.assertEqual(first[1], second[1])
        self.assertEqual(self.kinds(), ["npm-install", "browser-install", "run-server"])

    def test_concurrent_first_requests_install_once(self):
        port, _ = self.start_broker()
        version = "1.55.0"
        user_agent = f"Playwright/{version} (x64; macOS 15.0)"
        (self.control / "slow-version").write_text(version)
        with ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(self.request, port, "/ws", user_agent)
            self.wait_for_file("slow-started")
            second = pool.submit(self.request, port, "/ws", user_agent)
            time.sleep(0.2)
            (self.control / "slow-release").write_text("")
            responses = [first.result(timeout=10), second.result(timeout=10)]
        self.assertEqual([status for status, _, _ in responses], [307, 307])
        self.assertEqual(responses[0][1], responses[1][1])
        self.assertEqual(self.kinds(), ["npm-install", "browser-install", "run-server"])

    def test_slow_install_does_not_block_healthz_or_another_version(self):
        port, _ = self.start_broker()
        version = "1.55.0"
        (self.control / "slow-version").write_text(version)
        with ThreadPoolExecutor(max_workers=1) as pool:
            slow = pool.submit(self.request, port, "/ws", f"Playwright/{version} (x64; macOS 15.0)")
            self.wait_for_file("slow-started")
            started = time.monotonic()
            status, _, body = self.request(port, "/healthz")
            self.assertEqual((status, body), (200, "ok\n"))
            status, _, _ = self.request(port, "/ws", "Playwright/1.56.0 (x64; macOS 15.0)")
            self.assertEqual(status, 307)
            self.assertTrue(
                any(
                    record["kind"] == "npm-install" and record["version"] == "1.56.0"
                    for record in self.records()
                )
            )
            self.assertLess(time.monotonic() - started, 5)
            (self.control / "slow-release").write_text("")
            self.assertEqual(slow.result(timeout=10)[0], 307)

    def test_different_versions_get_different_backends(self):
        port, _ = self.start_broker()
        first = self.request(port, "/ws", "Playwright/1.55.0 (x64)")
        second = self.request(port, "/ws", "Playwright/1.56.0 (x64)")
        self.assertEqual((first[0], second[0]), (307, 307))
        self.assertNotEqual(first[1], second[1])
        installs = [r for r in self.records() if r["kind"] == "npm-install"]
        self.assertEqual(
            sorted(r["version"] for r in installs),
            ["1.55.0", "1.56.0"],
        )
        servers = [r for r in self.records() if r["kind"] == "run-server"]
        self.assertEqual(len(servers), 2)
        self.assertNotEqual(servers[0]["port"], servers[1]["port"])

    def test_killed_backend_restarts_without_reinstall(self):
        port, _ = self.start_broker()
        user_agent = "Playwright/1.55.0 (x64)"
        self.assertEqual(self.request(port, "/ws", user_agent)[0], 307)
        first = [r for r in self.records() if r["kind"] == "run-server"][0]
        os.kill(first["pid"], signal.SIGKILL)
        # A killed child stays a zombie until the broker polls it.
        self.wait_for_port_closed(first["port"])
        status, location, _ = self.request(port, "/ws", user_agent)
        self.assertEqual(status, 307)
        self.wait_for_exit(first["pid"])
        servers = [r for r in self.records() if r["kind"] == "run-server"]
        self.assertEqual(len(servers), 2)
        self.assertNotEqual(servers[0]["pid"], servers[1]["pid"])
        self.assertEqual(self.kinds().count("npm-install"), 1)
        self.assertEqual(self.kinds().count("browser-install"), 1)
        self.assertEqual(location, f"ws://127.0.0.1:{servers[1]['port']}/ws")

    def test_invalid_user_agent_is_rejected_without_running_anything(self):
        port, _ = self.start_broker()
        for user_agent in (
            None,
            "",
            "Mozilla/5.0",
            "Playwright/1.2.3;rm -rf /",
            "Playwright/../../x",
            "Playwright/1.2.3.4",
            "NotPlaywright/1.2.3",
        ):
            with self.subTest(user_agent=user_agent):
                status, location, body = self.request(port, "/ws", user_agent)
                self.assertEqual(status, 400)
                self.assertIsNone(location)
                self.assertEqual(len(body.strip().splitlines()), 1)
        self.assertEqual(self.records(), [])

    def test_healthz_needs_no_user_agent(self):
        port, _ = self.start_broker()
        status, _, body = self.request(port, "/healthz")
        self.assertEqual(status, 200)
        self.assertIn("ok", body)
        self.assertEqual(self.records(), [])

    def test_install_failure_returns_502_and_retries(self):
        port, _ = self.start_broker()
        (self.control / "fail-npm").write_text("")
        user_agent = "Playwright/1.55.0 (x64)"
        status, _, body = self.request(port, "/ws", user_agent)
        self.assertEqual(status, 502)
        self.assertEqual(len(body.strip().splitlines()), 1)
        self.assertEqual(self.kinds(), ["npm-failed"])
        status, location, _ = self.request(port, "/ws", user_agent)
        self.assertEqual(status, 307)
        self.assertIsNotNone(location)
        self.assertEqual(
            self.kinds(),
            ["npm-failed", "npm-install", "browser-install", "run-server"],
        )

    def test_browser_install_failure_returns_502_and_retries(self):
        port, _ = self.start_broker()
        (self.control / "fail-browser").write_text("")
        user_agent = "Playwright/1.55.0 (x64)"
        self.assertEqual(self.request(port, "/ws", user_agent)[0], 502)
        self.assertEqual(self.request(port, "/ws", user_agent)[0], 307)
        self.assertEqual(
            self.kinds(),
            ["npm-install", "browser-failed", "browser-install", "run-server"],
        )

    def test_max_versions_returns_503(self):
        port, _ = self.start_broker(max_versions=1)
        self.assertEqual(self.request(port, "/ws", "Playwright/1.55.0 (x64)")[0], 307)
        status, location, body = self.request(port, "/ws", "Playwright/1.56.0 (x64)")
        self.assertEqual(status, 503)
        self.assertIsNone(location)
        self.assertEqual(len(body.strip().splitlines()), 1)
        self.assertEqual(self.request(port, "/healthz")[0], 200)
        self.assertEqual(self.kinds().count("run-server"), 1)

    def test_sigterm_stops_backends_and_exits_zero(self):
        port, process = self.start_broker()
        self.assertEqual(self.request(port, "/ws", "Playwright/1.55.0 (x64)")[0], 307)
        backend = [r for r in self.records() if r["kind"] == "run-server"][0]
        process.terminate()
        self.assertEqual(process.wait(timeout=10), 0)
        self.wait_for_exit(backend["pid"])
        stderr = process.stderr.read()
        self.assertIn("stopped", stderr)


if __name__ == "__main__":
    unittest.main()
