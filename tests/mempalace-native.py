#!/usr/bin/env python3
"""Opt-in capture checks with installed MemPalace and a localhost fake embedder.

Uses synthetic transcripts and temporary storage. No model API or real history.
"""

import argparse
import http.server
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]


class Embedder(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        inputs = request["input"]
        data = [{"index": index, "embedding": [1.0, 0.5, 0.25, 0.125]} for index, _ in enumerate(inputs)]
        payload = json.dumps({"data": data}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


def write_claude(path, text, append=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a" if append else "w") as stream:
        for role, content in [("user", text), ("assistant", "Confirmed the synthetic decision.")]:
            message = {"type": role, "sessionId": "fixture-claude", "cwd": "/fixture/project",
                       "timestamp": "2026-10-21T12:00:00Z", "message": {"role": role, "content": content}}
            stream.write(json.dumps(message) + "\n")


def write_codex(path, marker, append=False, modern=True):
    path.parent.mkdir(parents=True, exist_ok=True)
    messages = [{"type": "session_meta", "payload": {"id": "fixture-codex", "cwd": "/fixture/project"}}]
    for role, kind, text in [("user", "input_text", marker), ("assistant", "output_text", "Confirmed the synthetic decision.")]:
        messages.append({"type": "response_item", "payload": {"type": "message", "role": role,
                          "content": [{"type": kind, "text": text}]}})
        if modern:
            item = {"type": "UserMessage" if role == "user" else "AgentMessage",
                    "content": [{"type": "text" if role == "user" else "Text", "text": text}]}
            messages.append({"type": "event_msg", "payload": {"type": "item_completed", "item": item}})
        else:
            messages.append({"type": "event_msg", "payload": {
                "type": "user_message" if role == "user" else "agent_message", "message": text}})
    with path.open("a" if append else "w") as stream:
        stream.write("".join(json.dumps(message) + "\n" for message in messages))


def check(binary_directory):
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Embedder)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        with tempfile.TemporaryDirectory(prefix="grimoire-native-capture-") as temporary:
            root = Path(temporary)
            home, binaries = root / "home", root / "bin"
            home.mkdir()
            binaries.mkdir()
            for name in ["mempalace", "mempalace-mcp"]:
                (binaries / name).symlink_to(binary_directory / name)
            (binaries / "python3").symlink_to(os.sys.executable)
            for name in ["claude", "codex", "opencode"]:
                (binaries / name).symlink_to("/bin/true")
            config_dir = home / "memory-config"
            config_dir.mkdir()
            palace = home / "palace"
            (config_dir / "config.json").write_text(json.dumps({
                "backend": "sqlite_exact", "palace_path": str(palace),
                "embedding_model": "openai-compat", "embedding_api_model": "grimoire-fixture",
                "embedding_api_url": f"http://127.0.0.1:{server.server_port}"}))
            env = {"HOME": str(home), "PATH": f"{binaries}:/usr/bin:/bin",
                   "MEMPALACE_CONFIG_DIR": str(config_dir), "ANONYMIZED_TELEMETRY": "false",
                   "HF_HUB_OFFLINE": "1", "TRANSFORMERS_OFFLINE": "1",
                   "XDG_STATE_HOME": str(home / ".local/state")}
            claude = home / ".claude/projects/project/session.jsonl"
            codex = home / ".codex/sessions/2026/10/21/rollout.jsonl"
            archive = home / ".codex/archived_sessions/archived.jsonl"
            write_claude(claude, "CLAUDE_FIRST_MARKER We chose sqlite for the synthetic service.")
            write_codex(codex, "CODEX_ONLY_MARKER We chose Rust for a different synthetic service.")
            write_codex(archive, "CODEX_ARCHIVE_MARKER This is an archived synthetic conversation.", modern=False)
            original = {path: path.read_bytes() for path in [claude, codex, archive]}

            def setup(client):
                result = subprocess.run([str(ROOT / "setup.sh"), "--with-mempalace", f"--only={client}", "none"],
                                        cwd=root, env=env, input="", capture_output=True, text=True, timeout=90)
                assert result.returncode == 0, result.stdout + result.stderr

            def documents():
                with sqlite3.connect(palace / "sqlite_exact.sqlite3") as db:
                    return dict(db.execute("SELECT id, document FROM documents WHERE document != ''"))

            setup("claude")
            baseline = documents()
            assert any("CLAUDE_FIRST_MARKER" in value for value in baseline.values()), baseline
            assert not any("CODEX_" in value for value in baseline.values()), baseline
            assert not (home / ".codex/hooks.json").exists()
            assert not (home / ".codex/config.toml").exists()
            assert all(path.read_bytes() == content for path, content in original.items())
            setup("claude")
            assert documents() == baseline, "Repeat import duplicated or changed stored records"
            print("Native Claude backfill, --only isolation, source preservation, and repeat import passed", flush=True)

            def hook(client, event, marker):
                transcript = claude if client == "claude" else codex
                writer = write_claude if client == "claude" else write_codex
                writer(transcript, marker + " This is another synthetic decision.", append=True)
                hook_file = ".claude/settings.json" if client == "claude" else ".codex/hooks.json"
                settings = json.loads((home / hook_file).read_text())
                command = settings["hooks"][event][-1]["hooks"][0]["command"]
                result = subprocess.run(["sh", "-c", command], cwd=root, env=env,
                                        input=json.dumps({"transcript_path": str(transcript)}),
                                        capture_output=True, text=True, timeout=60)
                assert result.returncode == 0, result.stderr
                assert json.loads(result.stdout) == {}
                deadline = time.monotonic() + 30
                while not any(marker in value for value in documents().values()) and time.monotonic() < deadline:
                    time.sleep(0.1)
                assert any(marker in value for value in documents().values()), "Hook did not persist the synthetic update"

            for event in ["PreCompact", "Stop", "SessionEnd"]:
                hook("claude", event, f"CLAUDE_{event}_MARKER")
            print("Native Claude PreCompact, Stop, and SessionEnd capture passed", flush=True)
            setup("codex")
            values = documents().values()
            assert any("CODEX_ONLY_MARKER" in value for value in values)
            assert any("CODEX_ARCHIVE_MARKER" in value for value in values)
            print("Native Codex session and archive import passed", flush=True)
            for event in ["PreCompact", "Stop", "SessionEnd"]:
                hook("codex", event, f"CODEX_{event}_MARKER")
            print("Native Codex PreCompact, Stop, and SessionEnd capture passed", flush=True)
    finally:
        server.shutdown()
        server.server_close()
        thread.join()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin-dir", type=Path, required=True, help="Directory containing installed MemPalace 3.12.0+grimoire.1 executables")
    args = parser.parse_args()
    check(args.bin_dir.expanduser().absolute())
