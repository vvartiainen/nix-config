import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[2] / "dotfiles/yabai/resize.sh"
FAKE_YABAI = """#!/bin/sh
case "$*" in
"-m query --spaces --space") printf '{"type":"%s"}\\n' "$LAYOUT" ;;
"-m config scroll_column_width") echo "$WIDTH" ;;
*)
  echo "$*" >>"$CALLS"
  [ "$*" != "$REJECT" ]
  ;;
esac
"""


class ResizeTests(unittest.TestCase):
    def resize(self, *args, layout, width="0.5000", reject=""):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            yabai = root / "yabai"
            yabai.write_text(FAKE_YABAI)
            yabai.chmod(0o755)
            calls = root / "calls"
            calls.touch()
            env = {
                "PATH": f"{root}:/usr/bin:/bin:{os.environ['PATH']}",
                "LC_ALL": "fi_FI.UTF-8",
                "LAYOUT": layout,
                "WIDTH": width,
                "REJECT": reject,
                "CALLS": str(calls),
            }
            result = subprocess.run([SCRIPT, *args], env=env, capture_output=True, text=True)
            return result.returncode, calls.read_text().splitlines()

    def test_scroll_changes_the_shared_column_width_within_limits(self):
        for args, width, expected in (
            (("wider",), "0.5000", "0.55"),
            (("narrower",), "0.5000", "0.45"),
            (("wider", "--fine"), "0.5000", "0.51"),
            (("narrower", "--fine"), "0.5000", "0.49"),
            (("wider",), "0.8800", "0.90"),
            (("narrower",), "0.1200", "0.10"),
        ):
            with self.subTest(args=args, width=width):
                self.assertEqual(
                    self.resize(*args, layout="scroll", width=width),
                    (0, [f"-m config scroll_column_width {expected}"]),
                )

    def test_bsp_resizes_the_window_and_falls_back_to_its_left_edge(self):
        self.assertEqual(
            self.resize("wider", layout="bsp"), (0, ["-m window --resize right:100:0"])
        )
        self.assertEqual(
            self.resize(
                "narrower", "--fine", layout="bsp", reject="-m window --resize right:-25:0"
            ),
            (0, ["-m window --resize right:-25:0", "-m window --resize left:-25:0"]),
        )

    def test_unknown_direction_changes_nothing(self):
        self.assertEqual(self.resize("sideways", layout="scroll"), (2, []))


if __name__ == "__main__":
    unittest.main()
