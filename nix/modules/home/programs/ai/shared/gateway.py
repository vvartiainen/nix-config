"""One launchd socket connection per MCP client, with a fixed upstream."""

import json
import subprocess

import anyio
import httpx
from mcp.client.streamable_http import streamable_http_client
from mcp.server.stdio import stdio_server


async def forward(source, destination):
    async with destination:
        async for message in source:
            if isinstance(message, Exception):
                raise message
            await destination.send(message)


async def main():
    headers = json.loads(subprocess.check_output(["@helper@"], stdin=subprocess.DEVNULL))
    async with (
        httpx.AsyncClient(headers=headers, trust_env=False, timeout=300) as client,
        stdio_server() as (requests, replies),
        streamable_http_client("@url@", http_client=client) as (responses, upstream, _),
        anyio.create_task_group() as tasks,
    ):
        tasks.start_soon(forward, responses, replies)
        await forward(requests, upstream)
        tasks.cancel_scope.cancel()


if __name__ == "__main__":
    anyio.run(main)
