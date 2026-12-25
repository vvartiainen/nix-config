"""Helpers shared by the AI behavior tests."""

import importlib.util
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[2]


def load_script(name, path):
    """Load the script at PATH as module NAME."""
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def bash():
    """Return the bash on PATH; the test process must have one."""
    path = shutil.which("bash")
    if path is None:
        raise RuntimeError("bash must be on PATH to run the script under test")
    return path
