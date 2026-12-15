"""Drive OpenCode's pipeline-status plugin through its plugin interface.

The plugin is loaded with Node the way OpenCode imports it, with a stand-in
for the hook registration. pipeline-status.py decides, as for Claude.
"""

import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PLUGIN = ROOT / "nix/modules/home/programs/ai/clients/opencode/pipeline-status.js"
SCRIPT = ROOT / "nix/modules/home/programs/ai/hooks/pipeline-status.py"

# Registers the plugin with a context that records its hook, then runs the
# hook for each event on stdin. A rejected call reports its error message.
DRIVER = """
const plugin = (await import(process.argv[2])).default;
const hooks = {};
await plugin.setup({ tool: { hook: async (name, callback) => { hooks[name] = callback; } } });
const events = JSON.parse(await new Response(process.stdin).text());
const results = [];
for (const event of events) {
  try {
    await hooks["execute.before"](event);
    results.push(null);
  } catch (error) {
    results.push(error.message);
  }
}
console.log(JSON.stringify({ id: plugin.id, hooks: Object.keys(hooks), results }));
"""


@unittest.skipUnless(shutil.which("node"), "requires Node to load the plugin module")
class PipelineStatusPluginTests(unittest.TestCase):
    def run_hook(self, events):
        with tempfile.TemporaryDirectory() as scratch:
            plugin = Path(scratch) / "plugin.mjs"
            plugin.write_text(
                PLUGIN.read_text()
                .replace("@python@", sys.executable)
                .replace("@script@", str(SCRIPT))
            )
            driver = Path(scratch) / "driver.mjs"
            driver.write_text(DRIVER)
            result = subprocess.run(
                ["node", str(driver), str(plugin)],
                input=json.dumps(events),
                capture_output=True,
                text=True,
                timeout=30,
                check=True,
            )
        return json.loads(result.stdout)

    def test_shell_pipelines_that_hide_a_check_are_rejected(self):
        shell = [
            {"tool": "shell", "input": {"command": command}}
            for command in (
                "pytest | tail -5",
                "set -o pipefail; pytest | tail -5",
                "git log | head",
                "nix flake check 2>&1 | grep error",
            )
        ]
        # Other tools carry no shell command, even with a command-like input.
        other = {"tool": "read", "input": {"command": "pytest | tail"}}
        output = self.run_hook([*shell, other])
        self.assertEqual(output["id"], "nix-config-pipeline-status")
        self.assertEqual(output["hooks"], ["execute.before"])
        blocked, pipefail, unrelated, nix, read = output["results"]
        self.assertIn("`pytest` runs in a pipeline", blocked)
        self.assertIn("set -o pipefail", blocked)
        self.assertIsNone(pipefail)
        self.assertIsNone(unrelated)
        self.assertIn("`nix check` runs in a pipeline", nix)
        self.assertIsNone(read)


if __name__ == "__main__":
    unittest.main()
