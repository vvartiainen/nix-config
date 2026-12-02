"""Merge Nix settings into a config file the app also writes.

The settings applied last time are kept in a state file, so keys removed
from Nix are removed from the config too, like `kubectl apply`. Keys the
app added are kept. Tables merge recursively. Arrays are replaced whole
unless a string list is explicitly marked for merging.
"""

import argparse
import json
import os
import sys
import tempfile
from copy import deepcopy

import tomli_w
from agent_config_validation import parse, validate

MOZLZ4_MAGIC = b"mozLz40\0"


def prune(current, old, new):
    """Drop keys that were in the old settings but are not in the new."""
    if not (isinstance(current, dict) and isinstance(old, dict)):
        return current
    result = dict(current)
    for key, old_value in old.items():
        if not isinstance(new, dict) or key not in new:
            result.pop(key, None)
        elif key in result:
            result[key] = prune(result[key], old_value, new[key])
    return result


def merge(current, new):
    """Recursively apply the new settings on top of the current config."""
    if not (isinstance(current, dict) and isinstance(new, dict)):
        return new
    result = dict(current)
    for key, value in new.items():
        result[key] = merge(result.get(key), value)
    return result


def string_list_path(value):
    path = json.loads(value)
    if not isinstance(path, list) or not path or not all(
        isinstance(key, str) for key in path
    ):
        raise argparse.ArgumentTypeError("expected a JSON array of keys")
    return path


def setting_table(settings, path):
    for key in path:
        settings = settings.get(key, {})
        if not isinstance(settings, dict):
            raise ValueError(f"{key} must contain a settings object")
    return settings


def merge_string_list(current, old, new):
    if not all(
        isinstance(words, list)
        and all(isinstance(word, str) for word in words)
        for words in (current, old, new)
    ):
        raise ValueError("expected lists of strings when merging settings")

    owned = set(old)
    removed = owned.difference(new)
    result = [word for word in current if word not in removed]
    seen = {word.casefold() for word in result}
    for word in new:
        if word.casefold() not in seen:
            result.append(word)
            seen.add(word.casefold())
            owned.add(word)
    # Track only entries inserted by Nix so later removals keep personal words.
    return result, [word for word in result if word in owned]


def load(path, fmt, default):
    """Read a config file; a missing or empty file gives the default."""
    try:
        with open(path, "rb") as f:
            data = f.read()
    except FileNotFoundError:
        return default
    if fmt == "jsonlz4":
        import lz4.block

        if not data.startswith(MOZLZ4_MAGIC):
            raise ValueError("invalid Mozilla LZ4 header")
        try:
            data = lz4.block.decompress(data.removeprefix(MOZLZ4_MAGIC))
        except lz4.block.LZ4BlockError as error:
            raise ValueError(str(error)) from error
        return parse(data.decode(), "json", path)
    if not data.strip():
        return default
    return parse(data.decode(), fmt, path)


def dump(value, fmt):
    if fmt == "toml":
        return tomli_w.dumps(value).encode()
    text = json.dumps(value, indent=2, sort_keys=True, ensure_ascii=False)
    data = (text + "\n").encode()
    if fmt == "jsonlz4":
        import lz4.block

        return MOZLZ4_MAGIC + lz4.block.compress(data, store_size=True)
    return data


def write(path, data, mode):
    """Replace the file atomically, keeping its permissions."""
    directory = os.path.dirname(path) or "."
    fd, tmp = tempfile.mkstemp(prefix=".merge-config-", dir=directory)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        os.unlink(tmp)
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("config", help="config file to update")
    parser.add_argument("--settings", required=True, help="Nix settings")
    parser.add_argument("--state", required=True, help="last applied")
    parser.add_argument(
        "--format",
        choices=["json", "jsonc", "jsonlz4", "toml"],
        default="json",
    )
    parser.add_argument("--schema", help="bundled schema name")
    parser.add_argument(
        "--merge-string-list",
        action="append",
        default=[],
        type=string_list_path,
        help="JSON key path to a string list that also keeps user entries",
    )
    parser.add_argument(
        "--initial",
        default="{}",
        help="JSON config to start from when the file does not exist",
    )
    args = parser.parse_args()

    path = args.config
    # Keep the file's permissions, but not those of a read-only store link.
    mode = 0o600
    if os.path.isfile(path) and not os.path.islink(path):
        mode = os.stat(path).st_mode & 0o777 | 0o200
    os.makedirs(os.path.dirname(path), exist_ok=True)

    try:
        current = load(path, args.format, json.loads(args.initial))
    except ValueError as e:
        sys.exit(f"merge-config: could not parse {path}: {e}")
    if not isinstance(current, dict):
        sys.exit(f"merge-config: expected an object in {path}")
    new = load(args.settings, "json", {})
    old = load(args.state, "json", {})

    state = deepcopy(new)
    merged = merge(prune(current, old, new), new)
    try:
        for keys in args.merge_string_list:
            parents, key = keys[:-1], keys[-1]
            value, owned = merge_string_list(
                setting_table(current, parents).get(key, []),
                setting_table(old, parents).get(key, []),
                setting_table(state, parents).get(key),
            )
            setting_table(merged, parents)[key] = value
            setting_table(state, parents)[key] = owned
        validate(merged, args.schema, path)
    except ValueError as error:
        sys.exit(f"merge-config: {error}")
    # A link from an older Home Manager generation is replaced with a
    # regular file instead of being written through into the Nix store.
    write(path, dump(merged, args.format), mode)

    os.makedirs(os.path.dirname(args.state), exist_ok=True)
    write(args.state, dump(state, "json"), 0o644)


if __name__ == "__main__":
    main()
