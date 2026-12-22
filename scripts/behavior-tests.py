"""Run behavior suites without reading real host configuration or credentials."""

import argparse
import ast
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys


FAST = {
    "repository": ["test_*.py"],
    "darwin": [
        "test_ask_ai.py",
        "test_default_apps.py",
        "test_open_in_kitty.py",
    ],
    "kitty": ["test_kitty_tab_bar.py"],
    "ai": [
        "test_agent_audit.py",
        "test_agent_browser.py",
        "test_betterleaks.py",
        "test_agent_hooks.py",
        "test_codex_worktree.py",
        "test_git_credential_forgejo.py",
        "test_opencode_agent_hub.py",
        "test_opencode_plugin.py",
        "test_pipeline_status.py",
        "test_pi_safehouse_startup.py",
        "test_pi_worktrees.py",
        "test_t3_codex.py",
    ],
    "yabai": ["test_resize.py"],
}


def skipped(output):
    """Yield the reason of each test that unittest reported as skipped."""
    for line in output.splitlines():
        # unittest prints the reason with repr(), so it may use either quote.
        match = re.search(r"\.\.\. skipped ('.*'|\".*\")$", line.rstrip())
        if match:
            yield ast.literal_eval(match.group(1))


def report_skips(outputs):
    """Print why tests were skipped, so that no suite passes silently."""
    counts = Counter(reason for output in outputs for reason in skipped(output))
    if not counts:
        return
    print(f"\nSkipped {sum(counts.values())} tests on {sys.platform}:", flush=True)
    for reason, count in sorted(counts.items()):
        print(f"  {count}x {reason}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--full", action="store_true", help="also test schemas, policy and Kitty runtime"
    )
    mode.add_argument(
        "--integration", action="store_true", help="run Safehouse and Neovim runtime tests"
    )
    args = parser.parse_args()
    root = Path.cwd()
    if not (root / "tests/repository/test_behavior_runner.py").is_file():
        parser.error("run from the repository root")
    env = dict(
        os.environ,
        PYTHONDONTWRITEBYTECODE="1",
        GIT_CONFIG_GLOBAL=os.devnull,
        GIT_CONFIG_NOSYSTEM="1",
    )
    commands = []
    # Unit suites run in parallel; runtime suites that launch apps run alone.
    serial = []

    def suite(directory, pattern):
        commands.append(
            [
                sys.executable,
                "-B",
                "-m",
                "unittest",
                "discover",
                "-s",
                f"tests/{directory}",
                "-p",
                pattern,
                "-v",
            ]
        )

    if args.integration:
        commands = serial
        for name in ("SAFEHOUSE", "PI_SANDBOX_TEST_ROOT", "NVIM_TEST_PLUGINS"):
            if not env.get(name) or not Path(env[name]).exists():
                parser.error(
                    f"{name} must name an existing integration-test path (see docs/maintenance.md)"
                )
        if sys.platform != "darwin":
            parser.error("Safehouse integration tests require macOS")
        suite("ai", "test_pi_safehouse.py")
        commands.append(
            ["nvim", "--headless", "-u", "NONE", "-i", "NONE", "-l", "tests/neovim/test-tools.lua"]
        )
    else:
        if args.full:
            if not env.get("AI_PERMISSION_FIXTURE"):
                parser.error("full tests require the packaged runner; use just integration")
            if not shutil.which("kitty"):
                parser.error("full tests require the configured Kitty installation on PATH")
        for directory, patterns in FAST.items():
            for pattern in patterns:
                suite(directory, pattern)
        commands.append(["node", "tests/darwin/test_t3_picker.mjs"])
        commands.append(["node", "tests/darwin/test_ai_chat.mjs"])
        # Synthetic System Events objects; never sends Apple Events.
        commands.append(["node", "tests/yabai/test_mission_control_space.mjs"])
        commands.append(["node", "tests/zen/test_zen_tab_shortcuts.mjs"])
        commands.append(["node", "tests/repository/test_agent_extensions.mjs"])
        if args.full:
            for pattern in (
                "test_agent_config_validation.py",
                "test_agent_hub_gateway.py",
                "test_cleanup_agent_config.py",
                "test_agent_permissions.py",
                "test_agent_skills.py",
            ):
                suite("ai", pattern)
            # Builds its scripts with Nix, which is too slow for the parallel
            # fast tier's time limit.
            suite("darwin", "test_agent_transcripts.py")
            for name in ("test_kitty_open_actions.py", "test_kitty_restart.py"):
                serial.append(
                    [
                        "kitty",
                        "+runpy",
                        f"import runpy; runpy.run_path('tests/kitty/{name}', run_name='__main__')",
                    ]
                )
    timeout = 120 if args.integration else 30

    def run(command):
        try:
            result = subprocess.run(
                command,
                env=env,
                timeout=timeout,
                stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                check=False,
            )
            return result.returncode != 0, result.stdout or ""
        except (OSError, subprocess.TimeoutExpired) as error:
            return True, f"{error}\n"

    with ThreadPoolExecutor(max_workers=max(1, min(len(commands), os.cpu_count() or 1))) as pool:
        results = list(pool.map(run, commands))
    results += [run(command) for command in serial]
    failed = False
    for command, (failure, output) in zip(commands + serial, results):
        print("+ " + " ".join(command), flush=True)
        print(output, end="", flush=True)
        failed |= failure
    report_skips(output for _, output in results)
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
