"""Refuses `server/discover`, so newer clients fall back to `initialize`."""

import json
import subprocess

import anyio
import httpx
from mcp.client.streamable_http import streamable_http_client
from mcp.server.stdio import stdio_server
from mcp.shared.message import SessionMessage
from mcp.types import (
    METHOD_NOT_FOUND,
    ErrorData,
    JSONRPCError,
    JSONRPCMessage,
    JSONRPCRequest,
    JSONRPCResponse,
)

HANDSHAKE = ("initialize", "notifications/initialized")


def session_terminated(root):
    """The SDK reports an upstream HTTP 404 as "Session terminated"."""
    return isinstance(root, JSONRPCError) and root.error.message == "Session terminated"


def method_not_found(request):
    error = ErrorData(code=METHOD_NOT_FOUND, message=f"Method not found: {request.method}")
    return SessionMessage(JSONRPCMessage(JSONRPCError(jsonrpc="2.0", id=request.id, error=error)))


class Bridge:
    def __init__(self, client, replies, tasks):
        self.client = client
        self.replies = replies
        self.tasks = tasks
        self.handshake = []
        self.lock = anyio.Lock()
        self.upstream = None
        self.unanswered = None

    async def send(self, message, retry=False):
        root = message.message.root
        if isinstance(root, JSONRPCRequest):
            self.unanswered[root.id] = (message, retry)
        await self.upstream.send(message)

    async def forward(self, requests):
        async for message in requests:
            if isinstance(message, Exception):
                raise message
            root = message.message.root
            if isinstance(root, JSONRPCRequest) and root.method == "server/discover":
                await self.replies.send(method_not_found(root))
                continue
            if getattr(root, "method", None) in HANDSHAKE:
                self.handshake.append(message)
            async with self.lock:
                await self.send(message)

    async def session(self, retries=(), *, task_status=anyio.TASK_STATUS_IGNORED):
        async with streamable_http_client("@url@", http_client=self.client) as (
            responses,
            upstream,
            _,
        ):
            await self.replay(responses, upstream)
            unanswered = {}
            self.upstream, self.unanswered = upstream, unanswered
            for message in retries:
                await self.send(message, retry=True)
            task_status.started()
            async for message in responses:
                await self.relay(upstream, unanswered, message)
                if upstream is not self.upstream and not unanswered:
                    break

    async def replay(self, responses, upstream):
        for message in self.handshake:
            await upstream.send(message)
            if isinstance(message.message.root, JSONRPCRequest):
                # The client already has the answer to its initialize request.
                reply = await responses.receive()
                if isinstance(reply, Exception):
                    raise reply
                if not isinstance(reply.message.root, JSONRPCResponse):
                    raise RuntimeError(f"the gateway refused a new session: {reply.message}")

    async def relay(self, upstream, unanswered, message):
        if isinstance(message, Exception):
            raise message
        root = message.message.root
        if isinstance(root, JSONRPCResponse | JSONRPCError):
            request, retried = unanswered.pop(root.id, (None, True))
            if session_terminated(root) and not retried:
                # A request that got 404 never ran; only the first failure replaces the session.
                async with self.lock:
                    if upstream is self.upstream:
                        await self.tasks.start(self.session, [request])
                    else:
                        await self.send(request, retry=True)
                return
        await self.replies.send(message)


async def main():
    headers = json.loads(subprocess.check_output(["@helper@"], stdin=subprocess.DEVNULL))
    async with (
        httpx.AsyncClient(headers=headers, trust_env=False, timeout=300) as client,
        stdio_server() as (requests, replies),
        # Closing the replies ends stdio_server's writer, so the bridge exits.
        replies,
        anyio.create_task_group() as tasks,
    ):
        bridge = Bridge(client, replies, tasks)
        await tasks.start(bridge.session)
        await bridge.forward(requests)
        tasks.cancel_scope.cancel()


if __name__ == "__main__":
    anyio.run(main)
