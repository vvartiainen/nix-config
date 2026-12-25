#!/usr/bin/env python3
"""Trust a remote SSH host key in the private nix-config host modules.

The Darwin configuration reads ssh-known-hosts.json from the host directory.
"""

import argparse
import base64
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


STATE = "ssh-known-hosts.json"
REPO = Path(__file__).resolve().parents[2]
DEFAULT_HOST_DIR = Path.home() / ".config/nix-config-host"

PREFERENCE = (
    "ssh-ed25519",
    "sk-ssh-ed25519@openssh.com",
    "ecdsa-sha2-nistp256",
    "ecdsa-sha2-nistp384",
    "ecdsa-sha2-nistp521",
    "sk-ecdsa-sha2-nistp256@openssh.com",
    "ssh-rsa",
    "ssh-dss",
)
BLOB = re.compile(r"[A-Za-z0-9+/]{32,}={0,2}")


def key_type(public_key):
    return public_key.split()[0]


def preference(public_key):
    kind = key_type(public_key)
    return PREFERENCE.index(kind) if kind in PREFERENCE else len(PREFERENCE)


def parse_keys(text):
    """Read plain public keys or unmarked known_hosts records."""
    keys = []
    for line in text.splitlines():
        fields = line.split()
        if not fields or fields[0].startswith("#"):
            continue
        if fields[0].startswith("@"):
            raise SystemExit(f"cannot import {fields[0]} as a directly trusted host key")
        if fields[0] not in PREFERENCE:
            fields = fields[1:]
        if len(fields) >= 2 and fields[0] in PREFERENCE and BLOB.fullmatch(fields[1]):
            key = " ".join(fields[:2])
            if key not in keys:
                keys.append(key)
    return keys


def fingerprint(public_key):
    """The SHA256 fingerprint `ssh-keygen -lf` prints."""
    blob = base64.b64decode(public_key.split()[1])
    digest = base64.b64encode(hashlib.sha256(blob).digest()).decode().rstrip("=")
    return "SHA256:" + digest


def host_names(host, port):
    # OpenSSH matches a non-default port only through the bracketed form.
    return [host] if port == 22 else [f"[{host}]:{port}"]


def entry_name(host, port):
    name = re.sub(r"[^A-Za-z0-9_-]+", "-", host).strip("-")
    return name if port == 22 else f"{name}-{port}"


def load_state(path):
    if not path.is_file():
        return {"hosts": {}}
    data = json.loads(path.read_text())
    hosts = data.get("hosts")
    if not isinstance(hosts, dict):
        raise SystemExit(f"{path} has no hosts object")
    return {"hosts": hosts}


def local_keys(names):
    """Keys the user's terminal already trusts for these host names."""
    keys = []
    for path in (Path.home() / ".ssh/known_hosts", Path.home() / ".ssh/known_hosts2"):
        if not path.is_file():
            continue
        for name in names:
            try:
                result = subprocess.run(
                    ["ssh-keygen", "-F", name, "-f", str(path)],
                    capture_output=True,
                    text=True,
                    timeout=10,
                )
            except (OSError, subprocess.SubprocessError) as error:
                raise SystemExit(f"cannot check {path}: {error}") from error
            if result.returncode == 1:
                continue
            result.check_returncode()
            keys.extend(key for key in parse_keys(result.stdout) if key not in keys)
    return keys


def scanned_keys(host, port):
    try:
        result = subprocess.run(
            ["ssh-keyscan", "-T", "5", "-p", str(port), "-t", "ed25519,ecdsa,ssh-rsa", host],
            capture_output=True,
            text=True,
            timeout=30,
        )
    except (OSError, subprocess.SubprocessError) as error:
        raise SystemExit(f"ssh-keyscan failed for {host}: {error}")
    return parse_keys(result.stdout)


def same_type(keys, public_key):
    return [key for key in keys if key_type(key) == key_type(public_key)]


def confirm(question):
    if not sys.stdin.isatty():
        return False
    return input(question).strip().lower() in {"y", "yes"}


def choose(values):
    return min(values, key=preference)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", help="SSH host name or address")
    parser.add_argument("--port", type=int, default=22)
    parser.add_argument("--host-dir", type=Path, default=DEFAULT_HOST_DIR)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--key", help="public key line, for example from ssh-keyscan")
    source.add_argument("--key-file", type=Path, help="file holding the host's public key")
    parser.add_argument("--fingerprint", help="required SHA256 fingerprint, such as SHA256:abc...")
    parser.add_argument("--yes", action="store_true", help="trust a scanned key without asking")
    parser.add_argument("--force", action="store_true", help="replace an existing key")
    parser.add_argument("--apply", action="store_true", help="run `just switch` afterwards")
    args = parser.parse_args(argv)

    if not re.fullmatch(r"[a-zA-Z0-9_:][a-zA-Z0-9_.:%-]*", args.host):
        parser.error("host must be a single literal hostname or IP address")
    if not 1 <= args.port <= 65535:
        parser.error("port must be between 1 and 65535")
    names = host_names(args.host, args.port)
    name = entry_name(args.host, args.port)

    given = parse_keys(args.key) if args.key else []
    if args.key_file:
        given = parse_keys(args.key_file.read_text())
    if (args.key or args.key_file) and not given:
        raise SystemExit("no public key found in the given key source")
    explicit = choose(given) if given else None

    local = local_keys(names)
    if explicit:
        chosen = explicit
        conflicts = [key for key in same_type(local, chosen) if key != chosen]
        if conflicts:
            detail = ", ".join(fingerprint(key) for key in conflicts)
            if not args.force:
                raise SystemExit(
                    f"~/.ssh/known_hosts trusts a different {key_type(chosen)} key ({detail}); "
                    "verify the server before replacing it with --force"
                )
            print(f"Replacing the {key_type(chosen)} key ~/.ssh/known_hosts trusts ({detail}).")
    elif local:
        chosen = choose(local)
        print(f"Using the key ~/.ssh/known_hosts already trusts for {names[0]}.")
    else:
        found = scanned_keys(args.host, args.port)
        if not found:
            raise SystemExit(f"no host key found for {args.host}; pass --key or --key-file")
        chosen = choose(found)
        print(f"{names[0]} offers {fingerprint(chosen)}:")
        print(f"  {chosen}")
        if not args.yes and not args.fingerprint and not confirm("Trust this key? [y/N] "):
            raise SystemExit("not trusted; rerun with --fingerprint SHA256:... or --yes")

    if args.fingerprint:
        expected = re.sub(r"^SHA256:", "", args.fingerprint.strip().lstrip("="))
        if expected.rstrip("=") != fingerprint(chosen).split(":", 1)[1]:
            raise SystemExit(
                f"fingerprint mismatch: expected SHA256:{expected}, got {fingerprint(chosen)}"
            )

    if not args.host_dir.is_dir():
        raise SystemExit(f"{args.host_dir} is missing; run `just init-host` first")
    default_nix = args.host_dir / "default.nix"
    if not default_nix.is_file():
        raise SystemExit(f"{default_nix} is missing; run `just init-host` first")

    state_path = args.host_dir / STATE
    legacy = args.host_dir / "ssh-known-hosts.nix"
    if legacy.is_file() and legacy.read_text().startswith("# Generated by `just known-host`"):
        raise SystemExit(
            "remove the old generated ssh-known-hosts.nix and its darwinModules import "
            "before updating ssh-known-hosts.json; keep any manual edits in a private module"
        )

    with (args.host_dir / ".known-host.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = load_state(state_path)
        previous = state["hosts"].get(name)
        if previous and previous.get("publicKey") != chosen:
            old = fingerprint(previous["publicKey"])
            if not args.force:
                raise SystemExit(
                    f"{name} already trusts {old}, not {fingerprint(chosen)}; "
                    "verify the server before replacing it with --force"
                )
            print(f"Replacing {old} for {name}.")
        entry = {"hostNames": names, "publicKey": chosen}
        if entry != previous:
            state["hosts"][name] = entry
            with tempfile.NamedTemporaryFile(mode="w", dir=args.host_dir, delete=False) as tmp:
                try:
                    json.dump(state, tmp, indent=2, sort_keys=True)
                    tmp.write("\n")
                    tmp.flush()
                    os.replace(tmp.name, state_path)
                finally:
                    Path(tmp.name).unlink(missing_ok=True)

    print(f"{', '.join(names)} is trusted as {fingerprint(chosen)} in {state_path}.")

    if not args.apply:
        print("\nNext steps:")
        print(f"  cd {REPO}")
        print("  just check-host")
        print("  just switch")
        print(f"  ssh-keygen -F '{names[0]}' -f /etc/ssh/ssh_known_hosts")
        return 0

    print(f"\nApplying from {REPO} ...")
    return subprocess.run(["just", "switch"], cwd=REPO).returncode


if __name__ == "__main__":
    sys.exit(main())
