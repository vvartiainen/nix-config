"""Run the Agent Hub MCP bridge against a fake gateway that forgets sessions.

Set AI_PERMISSION_FIXTURE to the JSON from permission-fixture.nix; the test
runs the bridge with the Python environment that launchd gets.
"""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import itertools
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import threading
import unittest


ROOT = Path(__file__).resolve().parents[2]
INITIALIZE = {
    "protocolVersion": "2025-06-18",
    "capabilities": {},
    "clientInfo": {"name": "client", "version": "1"},
}


class FakeGateway(BaseHTTPRequestHandler):
    """Streamable HTTP with sessions, like the gateway: an unknown session gets 404."""

    def do_POST(self):
        message = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        session = self.headers.get("Mcp-Session-Id")
        if message["method"] == "initialize":
            session = f"session-{next(self.server.ids)}"
            self.server.sessions.add(session)
        self.server.received.append((session, message))
        if session not in self.server.sessions:
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
        elif "id" not in message:
            self.send_response(202)
            self.send_header("Content-Length", "0")
            self.end_headers()
        else:
            if message["method"] == "initialize":
                result = {
                    "protocolVersion": message["params"]["protocolVersion"],
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": "fake-gateway", "version": "1"},
                }
            else:
                result = {"session": session}
            body = json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            if message["method"] == "initialize":
                self.send_header("Mcp-Session-Id", session)
            self.end_headers()
            self.wfile.write(body)

    def refuse(self):
        self.send_response(405)
        self.send_header("Content-Length", "0")
        self.end_headers()

    do_GET = do_DELETE = refuse

    def log_message(self, *args):
        pass


@unittest.skipUnless(os.environ.get("AI_PERMISSION_FIXTURE"), "requires generated fixture policy")
class AgentHubGatewayTests(unittest.TestCase):
    def setUp(self):
        fixture = json.loads(Path(os.environ["AI_PERMISSION_FIXTURE"]).read_text())
        python, isolated, _ = fixture["gateway"]["ProgramArguments"]
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), FakeGateway)
        self.server.ids = itertools.count(1)
        self.server.sessions = set()
        self.server.received = []
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        tmp = Path(self.enterContext(tempfile.TemporaryDirectory()))
        helper = tmp / "helper"
        helper.write_text("#!/bin/sh\necho '{}'\n")
        helper.chmod(0o700)
        bridge = tmp / "bridge.py"
        template = (ROOT / "nix/modules/home/programs/ai/agent-hub/gateway.py").read_text()
        url = f"http://127.0.0.1:{self.server.server_port}/mcp"
        bridge.write_text(template.replace("@helper@", str(helper)).replace("@url@", url))
        self.client, host = socket.socketpair()
        self.addCleanup(self.client.close)
        self.client.settimeout(15)
        self.process = subprocess.Popen(
            [python, isolated, bridge], stdin=host, stdout=host, stderr=subprocess.PIPE
        )
        host.close()
        self.addCleanup(self.stop_bridge)
        self.replies = self.client.makefile("rb")
        self.addCleanup(self.replies.close)

    def stop_bridge(self):
        self.client.shutdown(socket.SHUT_WR)
        try:
            self.assertEqual(self.process.wait(timeout=10), 0, self.process.stderr.read())
        finally:
            if self.process.poll() is None:
                self.process.kill()
            self.process.stderr.close()

    def send(self, message):
        self.client.sendall(json.dumps({"jsonrpc": "2.0", **message}).encode() + b"\n")

    def receive(self):
        return json.loads(self.replies.readline())

    def call(self, id, method):
        self.send({"id": id, "method": method})
        return self.receive()

    def initialize(self):
        self.send({"id": 1, "method": "initialize", "params": INITIALIZE})
        self.assertEqual(self.receive()["id"], 1)
        self.send({"method": "notifications/initialized"})
        self.assertEqual(
            self.call(2, "tools/list"),
            {"jsonrpc": "2.0", "id": 2, "result": {"session": "session-1"}},
        )

    def session(self, name):
        return [message for session, message in self.server.received if session == name]

    def test_newer_clients_fall_back_to_initialize(self):
        reply = self.call(0, "server/discover")
        self.assertEqual((reply["id"], reply["error"]["code"]), (0, -32601))

        self.initialize()
        self.assertEqual(self.server.received[0][1]["method"], "initialize")

    def test_requests_survive_a_forgotten_session(self):
        self.initialize()
        self.server.sessions.clear()

        self.assertEqual(
            self.call(3, "tools/list"),
            {"jsonrpc": "2.0", "id": 3, "result": {"session": "session-2"}},
        )
        # The next reply answers the next request: the client sees nothing of
        # the new session's handshake.
        self.assertEqual(
            self.call(4, "ping"), {"jsonrpc": "2.0", "id": 4, "result": {"session": "session-2"}}
        )
        new_session = self.session("session-2")
        self.assertEqual(
            [message["method"] for message in new_session],
            ["initialize", "notifications/initialized", "tools/list", "ping"],
        )
        self.assertEqual(new_session[0]["params"], INITIALIZE)

    def test_concurrent_requests_share_one_new_session(self):
        self.initialize()
        self.server.sessions.clear()

        for id in range(3, 8):
            self.send({"id": id, "method": "tools/list"})
        replies = sorted((self.receive() for _ in range(3, 8)), key=lambda reply: reply["id"])

        self.assertEqual(
            replies,
            [
                {"jsonrpc": "2.0", "id": id, "result": {"session": "session-2"}}
                for id in range(3, 8)
            ],
        )
        self.assertEqual(self.session("session-3"), [])


if __name__ == "__main__":
    unittest.main()
