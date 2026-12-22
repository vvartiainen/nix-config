"""Merge registered agent hooks while preserving unrelated settings and handlers."""

import argparse
import json
import os
from pathlib import Path
import tempfile


def install(source, destination, *markers, table="hooks"):
    """Merge the source's events into the destination's `table` key.

    Claude, Codex and Copilot keep events under "hooks". Antigravity keys its
    hooks.json by hook name, so its events go under one named entry. The
    source has the same layout as the destination.
    """
    if not markers or any(not marker for marker in markers):
        raise ValueError("managed hook command markers are required")
    path = Path(destination)
    current = json.loads(path.read_text()) if path.exists() else {}
    desired = json.loads(Path(source).read_text())
    if "version" in desired:
        current.setdefault("version", desired["version"])
    hooks = current.setdefault(table, {})
    # Store paths change on upgrades; identify our commands by stable fragments.
    for event, groups in hooks.items():
        kept = []
        for group in groups:
            if "hooks" in group:
                group["hooks"] = [
                    hook
                    for hook in group["hooks"]
                    if not any(marker in hook.get("command", "") for marker in markers)
                ]
                if group["hooks"]:
                    kept.append(group)
            elif not any(marker in group.get("command", "") for marker in markers):
                kept.append(group)
        hooks[event] = kept
    for event, groups in desired[table].items():
        hooks.setdefault(event, []).extend(groups)
    # Drop events left without handlers, such as one whose hooks were retired.
    current[table] = {event: groups for event, groups in hooks.items() if groups}
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, temporary = tempfile.mkstemp(dir=path.parent, prefix=".agent-hooks-")
    try:
        with os.fdopen(fd, "w") as out:
            json.dump(current, out, indent=2)
            out.write("\n")
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--table", default="hooks", help="key that holds the events")
    parser.add_argument("source")
    parser.add_argument("destination")
    parser.add_argument("markers", nargs="+")
    args = parser.parse_args()
    install(args.source, args.destination, *args.markers, table=args.table)
