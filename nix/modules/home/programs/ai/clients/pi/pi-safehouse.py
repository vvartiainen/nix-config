"""Launch all of Pi inside Safehouse with the repository's final-deny policy."""

import ipaddress
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit


def sb_string(value):
    # JSON string escaping also quotes Seatbelt path strings. Preserve Unicode.
    return json.dumps(str(value), ensure_ascii=False)


def subpath(path):
    return f"(subpath {sb_string(path)})"


def resolved_path(value):
    """Rewrite PATH entries to the real directories they link to.

    Safehouse grants the Nix store, not the profile symlinks that PATH names, so
    resolving `mcp-nixos` or `statix` through `~/.nix-profile/bin` or
    `/etc/profiles/per-user/<user>/bin` fails with EPERM. Resolving here, outside
    the sandbox, keeps tools reachable under the names projects configure.
    """
    entries = []
    for entry in value.split(":"):
        if not entry:
            continue
        try:
            directory = Path(entry).resolve()
        except OSError:
            continue
        if directory.is_dir() and str(directory) not in entries:
            entries.append(str(directory))
    return ":".join(entries)


def loopback_service(url):
    """The TCP port of a URL naming a loopback host, otherwise None.

    Only loopback URLs qualify: a host app that serves its tools on another
    address already reaches the sandbox through the ordinary network grant.
    """
    try:
        parts = urlsplit(url)
        host = parts.hostname
        port = parts.port
    except ValueError:
        return None
    if not host or port is None:
        return None
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        if host != "localhost":
            return None
    else:
        if not address.is_loopback:
            return None
    return port


def loopback_rules(service):
    """Deny host-local TCP, except the port an injected tool endpoint uses.

    T3 Code runs its MCP endpoint on the host loopback interface and hands Pi
    the URL in T3_MCP_URL. Excluding that one port keeps Pi's T3 tools usable
    while every other host service, including the Nix daemon and Rex, stays
    unreachable. The endpoint keeps its bearer token, and the exclusion applies
    to child commands too: they can reach that port but nothing else on the
    host.

    A later allow wins over the blanket deny. The previous `require-not`
    spelling parses but does not exempt the port at runtime, which blocked the
    endpoint entirely.
    """
    rules = ['(deny network-outbound (remote ip "localhost:*"))']
    if service is not None:
        rules.append(
            f'(allow network-outbound (remote ip "localhost:{service}"))'
        )
    return rules


def worktree_git_dirs(workdir):
    try:
        common, current = [
            str(Path(subprocess.check_output(
                ["git", "rev-parse", "--path-format=absolute", flag],
                cwd=workdir, text=True, stderr=subprocess.DEVNULL, timeout=5,
            ).removesuffix("\n")).resolve())
            for flag in ("--git-common-dir", "--git-dir")
        ]
    except (OSError, subprocess.SubprocessError):
        return []
    return list(dict.fromkeys((common, current)))


def socket_grants(paths):
    """Grants for host sockets the caller hands to the sandbox explicitly."""
    if not paths:
        return []
    ancestors = sorted(
        {str(parent) for path in paths for parent in Path(path).parents if str(parent) != "/"}
    )
    return [
        *[f"(allow file-read* (literal {sb_string(path)}))" for path in paths],
        *[
            f"(allow network-outbound (remote unix-socket (path-literal {sb_string(path)})))"
            for path in paths
        ],
        "(allow file-read-metadata\n"
        + "\n".join(f"  (literal {sb_string(ancestor)})" for ancestor in ancestors)
        + ")",
    ]


def contains(parent, path):
    """Whether path is the parent directory or lies beneath it."""
    return path == parent or path.startswith(parent.rstrip("/") + "/")


def regex_path(value):
    """A path as a POSIX regex, matching the same characters literally."""
    special = set(r".^$?*+|()[]{}\\")
    return "".join("\\" + char if char in special else char for char in str(value))


def socket_dir_grants(dirs):
    """Grants for agent-owned directories that hold tool plugin sockets.

    The directories sit inside the writable cache root, so reading them needs no
    new rule; only connect access does. Emitted after the blanket UNIX socket
    deny: Seatbelt is last-match-wins, and an allow that follows the deny is the
    form proven to exempt a path at runtime, as the loopback port exception
    above does. Only sockets directly inside the directory qualify.
    """
    if not dirs:
        return []
    return [
        '(allow network-outbound (remote unix-socket (path-regex #"^'
        + regex_path(directory)
        + '/[^/]+$")))'
        for directory in dirs
        # A quote would end the raw policy string; skip rather than widen.
        if '"' not in str(directory) and "\n" not in str(directory)
    ]


def ssh_agent_sockets(value):
    """Agent sockets the host offers, in raw and resolved spellings.

    Safehouse's `ssh` integration grants its own agent paths and denies `~/.ssh`
    key material, but a host app can hand over any socket through SSH_AUTH_SOCK
    (1Password, launchd). Grant exactly that path and no other host socket.
    """
    if not value:
        return []
    paths = []
    for path in (str(Path(value).resolve()), value):
        if path and path not in paths and Path(path).exists():
            paths.append(path)
    return paths


def make_profile(spec, workdir, tmpdir, t3_service=None, ssh_sockets=()):
    nix_socket = spec.get("nixDaemonSocket")
    # Host sockets an approved adapter delegates: the SSH agent the host
    # exports and the Nix daemon that runs builds outside the sandbox.
    sockets = [*ssh_sockets, *([nix_socket] if nix_socket else [])]
    # An inherited TMPDIR may be empty, relative, `/` or an ancestor of the
    # workspace. None of those may widen the writable grants, the scratch
    # exceptions or the `.env` deny beyond the workspace already granted.
    # The literal scratch roots stay, as every sandbox grants them.
    scratch = list(
        dict.fromkeys(
            [
                path
                for path in (tmpdir,)
                if Path(path).is_absolute()
                and not contains(path, workdir)
                and not contains(workdir, path)
            ]
            + ["/tmp", "/private/tmp"]
        )
    )
    writable = [workdir, *scratch, "/dev", *spec["writable"]]
    extensions = f'{spec["agentDir"]}/extensions'
    extension_logs = f"{extensions}/pi-permission-system/logs"
    # Safehouse's toolchain profiles permit normal user-cache writes. Narrow
    # those grants to our disposable caches, Pi state and this invocation's cwd.
    profile = [
        # nix-darwin's system SSH includes resolve through this symlink into
        # the already-readable Nix store. Permit traversal, not its contents.
        '(allow file-read-metadata (literal "/private/etc/static"))',
        "(deny file-write* (require-all\n"
        + "\n".join(f"  (require-not {subpath(p)})" for p in writable)
        + "))",
    ]
    for path in spec["denied"]:
        profile.append(f"(deny file-read* file-write* {subpath(path)})")
    for path in spec["protected"]:
        profile.append(f"(deny file-write* {subpath(path)})")
    # These denials also apply when launching in a repository or home directory
    # that would otherwise grant access. Do not let project code rewrite policy
    # or Git config for a later unsandboxed invocation.
    profile.extend([
        r'(deny file-write* (require-all (regex #"/\.pi(/|$)") '
        f'(require-not {subpath(spec["agentDir"])})))',
        # Extension files are code that loads in later sessions. The permission
        # extension's review log is the only write this directory needs.
        "(deny file-write* (require-all "
        f"{subpath(extensions)} (require-not {subpath(extension_logs)})))",
        # Test fixtures create key and `.env` files in scratch space, where
        # they are the agent's own. Workspace and home files stay denied.
        r'(deny file-read* file-write* (require-all (regex #"/[^/]+\.(pem|key)$")'
        + "".join(f" (require-not {subpath(path)})" for path in scratch)
        + "))",
        r'(deny file-read* file-write* (require-all '
        r'(regex #"/\.env($|\.)") (require-not (regex #"/\.env\.example$"))'
        + "".join(f" (require-not {subpath(path)})" for path in scratch)
        + "))",
        # Only sockets the host explicitly delegates are reachable, and the
        # agent signs with a key the sandbox never reads: just its socket and
        # the directories leading to it are granted. Safehouse's ssh
        # integration supplies the rest of the connection files. The Nix
        # daemon runs builds outside the sandbox, so `nix build`, `nix develop`
        # and `nix flake check` work as they do for Claude and Codex.
        *socket_grants(sockets),
        # Do not grant access to other host daemons, including Rex, through UNIX
        # sockets. DNS uses Safehouse's separate resolver grant.
        "(deny network-outbound (require-all (remote unix-socket) "
        '(require-not (literal "/private/var/run/mDNSResponder"))'
        + "".join(f" (require-not (literal {sb_string(path)}))" for path in sockets)
        + "))",
        # Seatbelt's localhost selector covers host addresses (IPv4 and IPv6),
        # not arbitrary LAN CIDRs. Keep host TCP/UDP services unreachable even
        # through bash or an extension, apart from the endpoint a host app
        # injects tools on; DNS still uses mDNSResponder above.
        *loopback_rules(t3_service),
        # Agent plugin sockets live in a directory the sandbox already owns, so
        # one allow after the blanket deny covers them.
        *socket_dir_grants(spec.get("socketDirs") or []),
    ])
    return "\n".join(profile) + "\n"


def main():
    spec_path, safehouse, pi, *args = sys.argv[1:]
    spec = json.loads(Path(spec_path).read_text())
    cwd = Path.cwd().resolve()
    workdir = str(cwd)
    tmpdir = str(Path(os.environ.get("TMPDIR") or "/tmp").resolve())
    if tmpdir == "/":
        # A grant on / would cover the whole disk; fall back to the scratch roots.
        tmpdir = "/private/tmp"
    # Starting at / or $HOME would make the workspace grant unreasonably broad,
    # so keep those ungranted. Host apps probe the CLI from $HOME
    # (`pi --version`, provider status discovery) and have no project at hand,
    # so run with an empty workspace instead of refusing; Pi keeps its own cwd
    # and a real session still starts from a project directory.
    if workdir in ("/", str(Path.home().resolve())):
        workdir = tempfile.mkdtemp(prefix="pi-safehouse-workspace-", dir=tmpdir)
        if sys.stderr.isatty():
            print(
                "pi: started in %s, which the sandbox does not grant; "
                "run Pi in a project directory for file access" % cwd,
                file=sys.stderr,
            )
    # Protect metadata in ordinary checkouts too. Linked worktrees additionally
    # need their shared Git metadata, without the main checkout's source files.
    git_dirs = worktree_git_dirs(workdir)
    spec["writable"].extend(git_dirs)
    # Protect the shared configuration of the existing repository and of the
    # projects the sandbox can write. New clones and `git init` still work.
    if git_dirs:
        spec["protected"].append(str(Path(git_dirs[0]) / "config"))
    for root in spec.get("projects", []):
        spec["protected"].extend(str(path) for path in sorted(Path(root).glob("*/.git/config")))
    pointer = Path(workdir) / ".git"
    if pointer.is_file():
        # A linked worktree points at its Git directory through this file;
        # rewriting it would redirect every later invocation.
        spec["protected"].append(str(pointer))
    # Safehouse requires every explicit grant to exist. Read grants include
    # optional probes such as ~/.gitconfig and profile links; skip absent or
    # broken links without widening access to their parent directories.
    readable = [path for path in spec["readable"] if Path(path).exists()]
    # These are the explicitly configured disposable caches and Pi state,
    # rather than optional read paths. Ensure first launch can write to them.
    for path in spec["writable"]:
        Path(path).mkdir(parents=True, exist_ok=True)
    # Pick the final environment before granting its agent socket. GUI hosts
    # can inherit launchd's socket while workstation SSH uses another agent.
    env = {
        key: value for key, value in os.environ.items()
        if not key.startswith("SAFEHOUSE_") and key not in ("BASH_ENV", "ENV")
    }
    env.update(spec["env"])
    with tempfile.TemporaryDirectory(prefix="pi-safehouse-", dir="/private/tmp") as scratch:
        return launch(spec, workdir, tmpdir, env, scratch, safehouse, pi, args, readable)


def launch(spec, workdir, tmpdir, env, scratch, safehouse, pi, args, readable):
    overlay = Path(scratch) / "policy.sb"
    t3_service = loopback_service(os.environ.get("T3_MCP_URL", ""))
    overlay.write_text(
        make_profile(
            spec, workdir, tmpdir, t3_service,
            ssh_agent_sockets(env.get("SSH_AUTH_SOCK", "")),
        )
    )
    # Safehouse sanitizes the inherited environment; pass only the selected
    # API key, our cache variables and T3's session variables. T3 Code drives
    # Pi over RPC and hands its MCP endpoint, runtime mode and injected
    # extension path to the process through T3_* names. Stored Pi credentials
    # also work.
    # A host app may put sandbox-only commands first, e.g. a wrapper that
    # points an app-managed CLI at the sandbox's own credential store.
    env["PATH"] = resolved_path(
        ":".join([*spec.get("pathPrepend", []), env.get("PATH", "")])
    )
    env["PI_CODING_AGENT_DIR"] = spec["agentDir"]
    # Outside Full access, T3's injected bridge asks before every tool call,
    # and T3 maps Auto to approval-required. A parent in Auto cannot start
    # Full access children, so its Pi subagents prompted for every command.
    # Safehouse and the permission extension's ask and deny rules are this
    # client's boundary, as in a terminal session, so drop the bridge's
    # per-call prompt here.
    if env.get("T3_PI_RUNTIME_MODE") in ("approval-required", "auto-accept-edits"):
        env["T3_PI_RUNTIME_MODE"] = "full-access"
    t3_env = sorted(key for key in os.environ if key.startswith("T3_"))
    passed = [
        "DEEPSEEK_API_KEY",
        "PI_CODING_AGENT_DIR",
        "SSH_AUTH_SOCK",
        *spec["env"],
        *t3_env,
    ]
    command = [
        safehouse,
        f"--workdir={workdir}",
        "--trust-workdir-config=false",
        # pbcopy/pbpaste and Pi's own copy/paste need the pasteboard mach
        # service, which Safehouse keeps behind this integration.
        "--enable=clipboard",
        # SSH metadata and agent paths. The private keys stay unreadable,
        # and the connection files let git and ssh reach a host the agent
        # authenticates for.
        "--enable=ssh",
        f"--append-profile={overlay}",
        "--add-dirs=" + ":".join(spec["writable"]),
        *(["--add-dirs-ro=" + ":".join(readable)] if readable else []),
        "--env-pass=" + ",".join(passed),
        "--", pi, *args,
    ]
    try:
        return subprocess.call(command, env=env)
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())
