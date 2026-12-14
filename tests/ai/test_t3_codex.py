"""Feed T3 requests through the same stdin filter as the Codex launcher."""

import json
from pathlib import Path
import subprocess
import sys
import unittest


FILTER = (
    Path(__file__).resolve().parents[2]
    / "nix/modules/home/programs/ai/clients/t3-code/codex-turns.py"
)


def turn(policy, reviewer="auto_review", **settings):
    return {
        "id": 42,
        "method": "turn/start",
        "params": {
            "threadId": "fixture",
            "input": [{"type": "text", "text": "a\nb 🚀"}],
            "approvalPolicy": "on-request",
            "approvalsReviewer": reviewer,
            "sandboxPolicy": policy,
            **settings,
        },
    }


def filter_messages(messages):
    lines = [json.dumps(msg, ensure_ascii=False) for msg in messages]
    result = subprocess.run(
        [sys.executable, "-I", FILTER, "t3-workspace"],
        input="".join(line + "\n" for line in lines),
        capture_output=True,
        text=True,
        check=True,
        timeout=10,
    )
    return lines, result.stdout.splitlines()


class CodexTurnTests(unittest.TestCase):
    def test_selects_profile_on_every_workspace_turn_including_after_full_access(self):
        messages = [
            turn({"type": "workspaceWrite"}),
            turn({"type": "dangerFullAccess"}, "user", approvalPolicy="never"),
            turn({"type": "workspaceWrite"}, "user"),
            turn({"type": "readOnly"}, "user", approvalPolicy="untrusted"),
            turn({"type": "workspaceWrite"}),
        ]
        _, output = filter_messages(messages)
        for index in (0, 2, 4):
            params = messages[index]["params"]
            del params["sandboxPolicy"]
            params["permissions"] = "t3-workspace"
        self.assertEqual(list(map(json.loads, output)), messages)

    def test_passes_custom_policies_and_other_messages_through_verbatim(self):
        workspace = {"type": "workspaceWrite"}
        messages = [
            {"id": 1, "result": {"decision": "accept"}},
            {"method": "initialized"},
            {"method": "thread/resume", "params": turn(workspace)["params"]},
            {"method": "turn/start", "params": {"threadId": "fixture"}},
            turn({**workspace, "writableRoots": ["/extra"]}),
            turn({**workspace, "networkAccess": False}),
            turn(workspace, runtimeWorkspaceRoots=["/extra"]),
            turn(workspace, permissions="other"),
            turn(workspace, approvalPolicy="untrusted"),
            turn(workspace, reviewer="unknown"),
        ]
        original, output = filter_messages(messages)
        self.assertEqual(output, original)
