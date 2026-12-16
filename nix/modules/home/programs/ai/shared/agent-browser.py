"""Route Playwright Test clients to sandboxed, version-matched browsers.

The broker listens on one fixed loopback port. A client's WebSocket handshake
names its Playwright version in the User-Agent; the broker ensures a Safehouse
sandbox runs `playwright run-server` for exactly that version and redirects
the client to it.
"""

import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import re
import signal
import socket
import subprocess
import sys
import threading
import time
from urllib.parse import urlsplit


VERSION_PATTERN = re.compile(r"(?:^| )Playwright/(\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?)(?: |$)")
START_TIMEOUT = 60.0

_log_lock = threading.Lock()


def log(message):
    with _log_lock:
        print(f"agent-browser: {message}", file=sys.stderr, flush=True)


class BrokerError(Exception):
    """A request could not be prepared; its message is safe to return."""


class TooManyVersions(BrokerError):
    pass


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
        listener.bind(("127.0.0.1", 0))
        return listener.getsockname()[1]


def port_open(port):
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as client:
        client.settimeout(0.25)
        return client.connect_ex(("127.0.0.1", port)) == 0


def terminate(process):
    if process.poll() is not None:
        return
    try:
        os.killpg(process.pid, signal.SIGTERM)
    except ProcessLookupError:
        return
    try:
        process.wait(timeout=5)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait(timeout=5)


class VersionState:
    def __init__(self):
        self.lock = threading.Lock()
        self.process = None
        self.port = None


class Broker:
    def __init__(self, state_dir, sandboxed_node, npm_cli, max_versions):
        self.state_dir = Path(state_dir)
        self.sandboxed_node = sandboxed_node
        self.npm_cli = npm_cli
        self.max_versions = max_versions
        self.versions = {}
        self.children = {}
        self.mutex = threading.Lock()
        self.stopping = False

    def _run(self, argv, action):
        try:
            result = subprocess.run(argv, capture_output=True, text=True)
        except OSError as error:
            log(f"{action} failed: {error}")
            raise BrokerError(f"{action} failed: {error.strerror or error}") from error
        if result.returncode != 0:
            lines = result.stderr.strip().splitlines()
            detail = lines[-1][:200] if lines else ""
            log(f"{action} failed (exit {result.returncode}){': ' + detail if detail else ''}")
            raise BrokerError(f"{action} failed (exit {result.returncode})")

    def _install(self, version, directory):
        cli = directory / "node_modules" / "playwright" / "cli.js"
        ready = directory / ".chromium-ready"
        directory.mkdir(parents=True, exist_ok=True)
        if not cli.is_file():
            log(f"installing Playwright {version}")
            self._run(
                [
                    self.sandboxed_node,
                    self.npm_cli,
                    "install",
                    "--no-audit",
                    "--no-fund",
                    "--ignore-scripts",
                    "--prefix",
                    str(directory),
                    f"playwright@{version}",
                ],
                f"Playwright {version} npm install",
            )
        if not ready.exists():
            log(f"installing Chromium for Playwright {version}")
            self._run(
                [
                    self.sandboxed_node,
                    str(cli),
                    "install",
                    "chromium",
                ],
                f"Playwright {version} Chromium install",
            )
            ready.write_text("")

    def _start(self, version, directory):
        port = free_port()
        argv = [
            self.sandboxed_node,
            str(directory / "node_modules" / "playwright" / "cli.js"),
            "run-server",
            "--port",
            str(port),
            "--host",
            "127.0.0.1",
        ]
        log(f"starting Playwright {version} server on port {port}")
        try:
            process = subprocess.Popen(argv, cwd=directory, start_new_session=True)
        except OSError as error:
            log(f"Playwright {version} server failed to start: {error}")
            reason = error.strerror or error
            raise BrokerError(f"Playwright {version} server failed to start: {reason}") from error
        with self.mutex:
            if not self.stopping:
                self.children[version] = process
        if self.stopping:
            terminate(process)
            raise BrokerError("shutting down")
        deadline = time.monotonic() + START_TIMEOUT
        while time.monotonic() < deadline:
            code = process.poll()
            if code is not None:
                log(f"Playwright {version} server exited with status {code}")
                with self.mutex:
                    self.children.pop(version, None)
                raise BrokerError(f"Playwright {version} server exited with status {code}")
            if port_open(port):
                log(f"Playwright {version} server ready on port {port}")
                return process, port
            time.sleep(0.1)
        log(f"Playwright {version} server did not listen within {int(START_TIMEOUT)}s")
        terminate(process)
        with self.mutex:
            self.children.pop(version, None)
        raise BrokerError(f"Playwright {version} server did not listen on port {port}")

    def ensure(self, version):
        with self.mutex:
            state = self.versions.get(version)
            if state is None:
                if len(self.versions) >= self.max_versions:
                    raise TooManyVersions(f"too many Playwright versions (max {self.max_versions})")
                state = VersionState()
                self.versions[version] = state
        with state.lock:
            with self.mutex:
                if self.stopping:
                    raise BrokerError("shutting down")
            if state.process is not None and state.process.poll() is None:
                return state.port
            if state.process is not None:
                log(f"Playwright {version} server exited; restarting")
                with self.mutex:
                    self.children.pop(version, None)
                state.process = None
                state.port = None
            directory = self.state_dir / version
            self._install(version, directory)
            process, port = self._start(version, directory)
            state.process = process
            state.port = port
            return port

    def close(self):
        with self.mutex:
            self.stopping = True
            children = list(self.children.items())
            self.children.clear()
        for version, process in children:
            log(f"stopping Playwright {version} server")
            terminate(process)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "agent-browser/1"

    def log_message(self, format, *args):
        pass

    def _reply(self, status, body, headers=()):
        payload = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Connection", "close")
        for name, value in headers:
            self.send_header(name, value)
        self.end_headers()
        self.close_connection = True
        if self.command != "HEAD":
            self.wfile.write(payload)

    def _handle(self):
        if self.command == "GET" and urlsplit(self.path).path == "/healthz":
            self._reply(200, "ok\n")
            return
        if not self.path.startswith("/"):
            self._reply(400, "unsupported request target\n")
            return
        user_agent = self.headers.get("User-Agent", "")
        match = VERSION_PATTERN.search(user_agent)
        if not match:
            self._reply(400, "missing or invalid Playwright version in User-Agent\n")
            return
        version = match.group(1)
        try:
            port = self.server.broker.ensure(version)
        except TooManyVersions as error:
            self._reply(503, f"{error}\n")
            return
        except BrokerError as error:
            self._reply(502, f"{error}\n")
            return
        location = f"ws://127.0.0.1:{port}{self.path}"
        self._reply(307, "redirecting\n", [("Location", location)])

    do_GET = _handle
    do_HEAD = _handle
    do_POST = _handle
    do_PUT = _handle
    do_PATCH = _handle
    do_DELETE = _handle
    do_OPTIONS = _handle


class BrokerServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, port, broker):
        self.broker = broker
        super().__init__(("127.0.0.1", port), Handler)


def parse_args(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--state-dir", required=True)
    parser.add_argument("--sandboxed-node", required=True)
    parser.add_argument("--npm-cli", required=True)
    parser.add_argument("--max-versions", type=int, default=8)
    args = parser.parse_args(argv)
    if not 0 < args.port < 65536:
        parser.error("--port must be between 1 and 65535")
    if args.max_versions < 1:
        parser.error("--max-versions must be positive")
    return args


def main(argv=None):
    args = parse_args(argv)
    state_dir = Path(args.state_dir)
    state_dir.mkdir(parents=True, exist_ok=True)
    broker = Broker(state_dir, args.sandboxed_node, args.npm_cli, args.max_versions)
    try:
        server = BrokerServer(args.port, broker)
    except OSError as error:
        log(f"cannot listen on 127.0.0.1:{args.port}: {error}")
        return 1

    def stop(signum, frame):
        log(f"received signal {signum}")
        raise SystemExit(0)

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    log(f"listening on 127.0.0.1:{args.port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        broker.close()
        log("stopped")
    return 0


if __name__ == "__main__":
    sys.exit(main())
