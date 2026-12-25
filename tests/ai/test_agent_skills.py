import json
import os
from pathlib import Path
import unittest


@unittest.skipUnless(os.environ.get("AI_PERMISSION_FIXTURE"), "requires generated fixture policy")
class AgentSkillTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.fixture = json.loads(Path(os.environ["AI_PERMISSION_FIXTURE"]).read_text())

    def test_agent_hub_skill_links_for_codex_pi_and_claude(self):
        for name in (
            ".agents/skills/agent-hub",
            ".claude/skills/agent-hub",
        ):
            self.assertIn(name, self.fixture["skillLinks"])


if __name__ == "__main__":
    unittest.main()
