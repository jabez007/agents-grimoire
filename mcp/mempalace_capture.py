#!/usr/bin/env python3
"""Merge lifecycle hooks and import only the selected client's transcripts."""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
from contextlib import contextmanager
from datetime import UTC, datetime

# Allow direct execution by path from any working directory.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from shared.client_config import config_path, write_config

MARKER = " # agents-grimoire: mempalace"
EVENTS = ("Stop", "PreCompact", "SessionEnd")
SUPPORTED = ("claude", "codex")


def client_directory(client):
    name, fallback = ("CLAUDE_CONFIG_DIR", ".claude") if client == "claude" else ("CODEX_HOME", ".codex")
    return Path(os.environ.get(name) or Path.home() / fallback).expanduser()


def transcript_roots(client):
    root = client_directory(client)
    return [root / "projects"] if client == "claude" else [root / "sessions", root / "archived_sessions"]


def capture_target(client):
    path = config_path(client).resolve()
    if client == "codex":
        import tomllib
        config = tomllib.loads(path.read_text())
        entry = config["mcp_servers"]["mempalace"]
    else:
        entry = json.loads(path.read_text())["mcpServers"]["mempalace"]
    if entry.get("disabled") is True or entry.get("enabled") is False:
        return None
    command, arguments = entry.get("command"), entry.get("args", [])
    if not isinstance(command, str) or Path(command).name != "mempalace-mcp" or "url" in entry:
        raise ValueError("automatic capture needs a local mempalace-mcp entry; custom/remote registration was preserved")
    if not isinstance(arguments, list) or any(not isinstance(value, str) for value in arguments):
        raise ValueError("invalid MemPalace server arguments")
    target_args = []
    index = 0
    while index < len(arguments):
        flag = arguments[index]
        if flag not in ("--transport", "--palace", "--backend") or index + 1 >= len(arguments):
            raise ValueError("automatic capture cannot interpret custom MemPalace server arguments")
        value = arguments[index + 1]
        if flag == "--transport":
            if value != "stdio":
                raise ValueError("automatic capture requires local stdio transport")
        else:
            target_args.extend([flag, value])
        index += 2
    environment = entry.get("env", {})
    if not isinstance(environment, dict) or any(not isinstance(value, str) for value in environment.values()):
        raise ValueError("invalid MemPalace environment")
    return target_args, {**os.environ, **environment, "ANONYMIZED_TELEMETRY": "false"}


def state_directory():
    root = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
    directory = root / "agents-grimoire/mempalace"
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    return directory


@contextmanager
def capture_lock(wait):
    path = state_directory() / "capture.lock"
    descriptor = os.open(path, os.O_CREAT | os.O_RDWR, 0o600)
    with os.fdopen(descriptor, "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
        except BlockingIOError:
            yield False
            return
        try:
            yield True
        finally:
            fcntl.flock(lock, fcntl.LOCK_UN)


def record(client, status, **details):
    """Append one capture outcome. Details name files and error types, never transcript text."""
    entry = {
        "time": datetime.now(UTC).isoformat(timespec="seconds"),
        "client": client,
        "status": status,
        **details,
    }
    descriptor = os.open(
        state_directory() / "capture.log", os.O_CREAT | os.O_APPEND | os.O_WRONLY, 0o600
    )
    with os.fdopen(descriptor, "a") as stream:
        stream.write(json.dumps(entry) + "\n")


def error_types(stderr):
    """Exception class names in MemPalace's stderr. Its messages can quote transcripts."""
    names = re.findall(rb"\b([A-Z]\w*(?:Error|Exception))\b", stderr)
    return sorted({name.decode() for name in names})


def session_cwd(source):
    """The working directory a transcript records: Claude's cwd, or Codex's session_meta payload.cwd."""
    with source.open(encoding="utf-8", errors="replace") as stream:
        for _, line in zip(range(200), stream):
            if '"cwd"' not in line:
                continue
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            payload = entry.get("payload") if isinstance(entry, dict) else None
            for holder in (entry, payload):
                cwd = holder.get("cwd") if isinstance(holder, dict) else None
                if isinstance(cwd, str) and cwd.strip():
                    return Path(cwd)
    return None


def project_root(cwd):
    """The main checkout of the repository containing cwd, or cwd outside a repository.

    Linked worktrees resolve to the repository they were created from. A
    directory that no longer exists falls back to the worktree path markers
    MemPalace's own hooks recognize.
    """
    for marker in ("/.claude/worktrees/", "/.worktrees/"):
        if marker in str(cwd):
            return Path(str(cwd).split(marker, 1)[0])
    try:
        result = subprocess.run(
            [
                "git",
                "-C",
                str(cwd),
                "rev-parse",
                "--path-format=absolute",
                "--git-common-dir",
                "--show-toplevel",
            ],
            capture_output=True,
            text=True,
            timeout=10,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return cwd
    lines = result.stdout.splitlines()
    if result.returncode or len(lines) != 2:
        return cwd
    common, toplevel = Path(lines[0]), Path(lines[1])
    return common.parent if common.name == ".git" else toplevel


def project_wing(source):
    """The wing for a transcript: its repository's directory name, slugged as MemPalace does.

    Sessions in the home directory share the per-machine wing MemPalace's own
    hooks use. Returns None when the transcript records no working directory,
    which leaves MemPalace's default wing in place.
    """
    cwd = session_cwd(source)
    if cwd is None:
        return None
    if cwd == Path.home():
        return {"darwin": "mac", "win32": "windows"}.get(
            sys.platform, "linux"
        ) + "_workstation"
    # Mirrors mempalace.config.normalize_wing_name (3.12.0). This script runs on
    # the system interpreter, which cannot import MemPalace, and MemPalace
    # files an explicit --wing as given.
    slug = project_root(cwd).name.lower().replace(" ", "_").replace("-", "_")
    slug = re.sub(r"\.{2,}", ".", re.sub(r"[^\w.']+", "_", slug))
    return slug[:120].strip("_.'") or "sessions"


class UnsupportedTranscript(ValueError):
    """MemPalace's parser found no conversation it can file in this transcript.

    A ValueError, so hook workers keep the transcript pending like any failed
    import. Setup counts these and continues, because a transcript with no
    supported conversation, such as an empty session, would otherwise block
    every transcript after it.
    """


def mine(client, executable, source, target):
    arguments, environment = target
    wing = project_wing(source)
    command = [executable, *arguments, "mine", str(source), "--mode", "convos"]
    result = subprocess.run(
        command + (["--wing", wing] if wing else []),
        env=environment,
        capture_output=True,
        timeout=3600,
        check=False,
    )
    if b"source remains eligible for retry" in result.stderr:
        record(
            client,
            "unsupported transcript; parser update required; import remains pending",
            source=source.name,
        )
        raise UnsupportedTranscript(
            f"MemPalace skipped an unsupported {client} transcript; parser update required"
        )
    if result.returncode:
        record(
            client,
            "import failed; rerun setup to retry",
            source=source.name,
            exit=result.returncode,
            errors=error_types(result.stderr),
        )
        raise ValueError(
            f"MemPalace import failed for {client}: {source} (exit {result.returncode}); rerun setup to retry"
        )
    record(client, "imported", source=source.name, wing=wing)


def merge_hooks(client, executable):
    path = client_directory(client) / ("settings.json" if client == "claude" else "hooks.json")
    path = path.resolve()
    original = path.read_bytes() if path.exists() else None
    settings = json.loads(original) if original and original.strip() else {}
    if not isinstance(settings, dict):
        raise ValueError("hook settings must be a JSON object")
    hooks = settings.setdefault("hooks", {})
    if not isinstance(hooks, dict):
        raise ValueError("hooks must be an object")
    for event in EVENTS:
        groups = hooks.setdefault(event, [])
        if not isinstance(groups, list):
            raise ValueError(f"{event} hook groups must be an array")
        updated = []
        for group in groups:
            if not isinstance(group, dict) or not isinstance(group.get("hooks"), list):
                raise ValueError(f"invalid {event} hook group")
            remaining = []
            for handler in group["hooks"]:
                if not isinstance(handler, dict):
                    raise ValueError(f"invalid {event} hook handler")
                command = handler.get("command", "")
                managed = handler.get("type") == "command" and isinstance(command, str) and command.endswith(MARKER)
                if not managed:
                    remaining.append(handler)
            if remaining or not group["hooks"]:
                updated.append({**group, "hooks": remaining})
        command = shlex.join([sys.executable, str(Path(__file__).resolve()), "hook", client, executable, event]) + MARKER
        updated.append({"hooks": [{"type": "command", "command": command,
                                   "timeout": 3 if event == "SessionEnd" else 120}]})
        hooks[event] = updated
    if original and original.strip() and json.loads(original) == settings:
        print(f"  MemPalace auto-save hooks already configured for {client}")
        return
    rendered = (json.dumps(settings, indent=2, ensure_ascii=False) + "\n").encode()
    write_config(path, original, rendered, "mempalace")
    print(f"  Configured MemPalace auto-save hooks for {client}: {path}")


def setup(client, executable):
    if client not in SUPPORTED:
        print(f"  {client}: MCP configured; automatic capture is not supported, so no history was imported")
        return
    target = capture_target(client)
    if target is None:
        print(f"  {client}: existing MemPalace entry is disabled; hooks and import were skipped")
        return
    merge_hooks(client, executable)
    if client == "codex":
        print("  Codex: review and trust the installed hooks with /hooks before auto-save can run.")
    sources = [path for root in transcript_roots(client) if root.is_dir()
               for path in sorted(root.rglob("*.jsonl")) if valid_transcript(client, path)]
    if not sources:
        print(f"  {client}: no existing transcripts found; hooks will capture future sessions")
        return
    unsupported = 0
    with capture_lock(wait=True):
        print(f"  Importing {len(sources)} {client} user transcripts; unchanged files are skipped. First use may download an embedding model.", flush=True)
        for source in sources:
            try:
                mine(client, executable, source, target)
            except UnsupportedTranscript:
                unsupported += 1
    print(f"  Imported {client} transcript history; source files were left unchanged")
    if unsupported:
        noun = "transcript" if unsupported == 1 else "transcripts"
        print(f"  Skipped {unsupported} {client} {noun} MemPalace cannot parse; "
              f"capture.log names them, and a later setup retries them")


def valid_transcript(client, path):
    if path.is_symlink() or path.suffix != ".jsonl" or not path.is_file():
        return False
    resolved = path.resolve()
    if not any(resolved.is_relative_to(root.resolve()) for root in transcript_roots(client)):
        return False
    return not agent_transcript(client, path)


def agent_transcript(client, path):
    """Use the original session metadata so later guardian context cannot change ownership."""
    if client == "claude":
        return any(part.lower() == "subagents" for part in path.parts)
    with path.open(encoding="utf-8", errors="replace") as stream:
        for line in stream:
            try:
                entry = json.loads(line)
            except ValueError:
                continue
            if isinstance(entry, dict) and entry.get("type") == "session_meta":
                payload = entry.get("payload")
                source = payload.get("source") if isinstance(payload, dict) else None
                return isinstance(source, dict) and "subagent" in source
    return False


def pending_files(client, executable, source):
    identity = json.dumps([client, executable, str(source.absolute()), str(config_path(client))])
    key = hashlib.sha256(identity.encode()).hexdigest()
    directory = state_directory() / "pending"
    directory.mkdir(mode=0o700, exist_ok=True)
    return directory / (key + ".pending"), directory / (key + ".lock")


def enqueue(client, executable, source):
    pending, _ = pending_files(client, executable, source)
    descriptor = os.open(pending, os.O_CREAT | os.O_WRONLY, 0o600)
    os.close(descriptor)


def worker(client, executable, source, wait=False):
    if not valid_transcript(client, source):
        return
    pending, lease_path = pending_files(client, executable, source)
    descriptor = os.open(lease_path, os.O_CREAT | os.O_RDWR, 0o600)
    with os.fdopen(descriptor, "w") as lease:
        while True:
            try:
                fcntl.flock(lease, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
            except BlockingIOError:
                return  # The active worker drains this transcript's pending saves.
            try:
                while pending.exists():
                    pending.unlink(missing_ok=True)
                    target = capture_target(client)
                    if target is None:
                        return
                    try:
                        with capture_lock(wait=True):
                            mine(client, executable, source, target)
                    except (OSError, ValueError, subprocess.SubprocessError):
                        enqueue(client, executable, source)
                        raise
            finally:
                fcntl.flock(lease, fcntl.LOCK_UN)
            # Recheck after releasing the lease. A hook racing with shutdown
            # either leaves work here or starts a new worker that takes the lease.
            if not pending.exists():
                return


def hook(client, executable, event):
    data = json.load(sys.stdin)
    if not isinstance(data, dict):
        raise ValueError("invalid hook input")
    source = Path(data.get("transcript_path") or "")
    if not valid_transcript(client, source) or data.get("stop_hook_active") is True:
        return
    enqueue(client, executable, source)
    if event == "PreCompact":
        worker(client, executable, source, wait=True)
    else:
        # SessionEnd has a short native timeout. Detach with no inherited pipes
        # so capture can finish after the client exits. Stop uses the same path.
        subprocess.Popen([sys.executable, str(Path(__file__).resolve()), "worker", client, executable, str(source)],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                         start_new_session=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["setup", "hook", "worker"])
    parser.add_argument("client")
    parser.add_argument("executable")
    parser.add_argument("value", nargs="?")
    args = parser.parse_args()
    try:
        if args.action == "setup":
            setup(args.client, args.executable)
        elif args.action == "hook":
            hook(args.client, args.executable, args.value)
        else:
            worker(args.client, args.executable, Path(args.value))
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        if args.action == "setup":
            raise
        record(args.client, "auto-save failed; rerun setup or retry the transcript import")
    finally:
        if args.action == "hook":
            print("{}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        sys.exit(f"Cannot configure MemPalace capture: {error}")
