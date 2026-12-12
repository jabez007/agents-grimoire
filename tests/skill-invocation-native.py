#!/usr/bin/env python3
"""Probe installed clients against a localhost provider that rejects inference.

These opt-in checks exercise native discovery and explicit skill expansion.
They require installed CLIs and permission to bind localhost sockets.
"""

import argparse
import base64
from contextlib import contextmanager
import http.server
import json
import os
from pathlib import Path
import re
import select
import shutil
import subprocess
import tempfile
import threading
import time
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
MANUAL = {
    path.parent.name: path
    for path in (ROOT / "skills").glob("*/SKILL.md")
    if "disable-model-invocation: true" in path.read_text().split("---", 2)[1]
}


def strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, (list, dict)):
        for child in value.values() if isinstance(value, dict) else value:
            yield from strings(child)


def body(name):
    return MANUAL[name].read_text().split("---", 2)[2].strip()


def check_catalog(names):
    names = set(names)
    assert "diagnosing-bugs" in names, "Automatic control skill was not discovered"
    assert not names & MANUAL.keys(), f"Manual skills advertised: {names & MANUAL.keys()}"


@contextmanager
def provider():
    requests = []

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_POST(self):
            requests.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
            payload = json.dumps({"type": "error", "error": {
                "type": "invalid_request_error", "message": "Fixture rejects inference"
            }}).encode()
            self.send_response(400)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    worker = threading.Thread(target=server.serve_forever, daemon=True)
    worker.start()
    try:
        yield f"http://127.0.0.1:{server.server_port}", requests
    finally:
        server.shutdown()
        server.server_close()
        worker.join()


def captured(requests):
    deadline = time.monotonic() + 25
    while not requests and time.monotonic() < deadline:
        time.sleep(0.05)
    assert requests, "Client never reached the localhost provider"
    return list(strings(requests))


@contextmanager
def fixture(client):
    with tempfile.TemporaryDirectory(prefix="grimoire-native-invocation-") as temporary:
        root = Path(temporary)
        home, project = root / "home", root / "project"
        project.mkdir()
        subprocess.run(["git", "init", "-q", str(project)], check=True)
        # Setup links skills into the shared folder, and into Claude Code's own
        # folder for Claude only. OpenCode also reads ~/.claude/skills, so its
        # check gets the shared folder alone.
        folders = [".agents/skills"]
        if client == "claude":
            folders.append(".claude/skills")
        for relative in folders:
            directory = home / relative
            directory.mkdir(parents=True)
            for skill in (ROOT / "skills").iterdir():
                if (skill / "SKILL.md").is_file():
                    (directory / skill.name).symlink_to(skill, target_is_directory=True)
        (home / ".codex").mkdir()
        authority = (ROOT / "instructions/authority.md").read_text()
        (project / "AGENTS.md").write_text(authority)
        (project / "CLAUDE.md").write_text(authority)
        # Do not inherit credentials, MCP configuration, or user session stores.
        env = {"PATH": os.environ["PATH"], "HOME": str(home),
               "CODEX_HOME": str(home / ".codex"),
               "CLAUDE_CONFIG_DIR": str(home / ".claude"),
               "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
               "OPENCODE_DISABLE_MODELS_FETCH": "true",
               "OPENCODE_DISABLE_AUTOUPDATE": "true",
               "OPENCODE_SERVER_PASSWORD": "fixture-only-password"}
        for name, relative in [("CONFIG", ".config"), ("CACHE", ".cache"),
                               ("DATA", ".local/share"), ("STATE", ".local/state")]:
            env[f"XDG_{name}_HOME"] = str(home / relative)
        yield home, project, env


@contextmanager
def process(command, project, env):
    with tempfile.TemporaryFile() as errors:
        child = subprocess.Popen(command, cwd=project, env=env, stdin=subprocess.PIPE,
                                 stdout=subprocess.PIPE, stderr=errors)
        try:
            yield child
        except Exception:
            errors.seek(0)
            print(errors.read().decode(errors="replace")[-2000:])
            raise
        finally:
            child.terminate()
            try:
                child.wait(timeout=5)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
            child.stdin.close()
            child.stdout.close()


class RPC:
    def __init__(self, child):
        self.child, self.buffer, self.counter = child, b"", 0

    def call(self, method, params):
        self.counter += 1
        request_id = self.counter
        self.child.stdin.write((json.dumps({"jsonrpc": "2.0", "id": request_id,
                                           "method": method, "params": params}) + "\n").encode())
        self.child.stdin.flush()
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            if b"\n" in self.buffer:
                line, self.buffer = self.buffer.split(b"\n", 1)
                message = json.loads(line)
                if message.get("id") == request_id:
                    assert "error" not in message, message
                    return message["result"]
            elif select.select([self.child.stdout], [], [], 0.2)[0]:
                chunk = os.read(self.child.stdout.fileno(), 65536)
                assert chunk, "App server exited before its response"
                self.buffer += chunk
        raise TimeoutError(f"App-server timeout: {method}")


def codex(home, project, env, url, requests):
    (home / ".codex/config.toml").write_text(
        'model = "fixture"\nmodel_provider = "fixture"\n'
        '[model_providers.fixture]\nname = "fixture"\n'
        f'base_url = "{url}/v1"\nwire_api = "responses"\n'
        'requires_openai_auth = false\nrequest_max_retries = 0\nstream_max_retries = 0\n')
    with process(["codex", "app-server", "--stdio"], project, env) as child:
        rpc = RPC(child)
        rpc.call("initialize", {"clientInfo": {"name": "grimoire-fixture", "version": "1"},
                                "capabilities": {"experimentalApi": True}})
        child.stdin.write(b'{"jsonrpc":"2.0","method":"initialized"}\n')
        child.stdin.flush()
        for name in [None, *sorted(MANUAL)]:
            requests.clear()
            thread = rpc.call("thread/start", {"cwd": str(project), "model": "fixture",
                "modelProvider": "fixture", "approvalPolicy": "never",
                "sandbox": "read-only", "ephemeral": True})["thread"]["id"]
            inputs = [{"type": "text", "text": f"Use ${name}" if name else "Fix the failing test"}]
            if name:
                inputs.append({"type": "skill", "name": name, "path": str(MANUAL[name])})
            rpc.call("turn/start", {"threadId": thread, "input": inputs})
            texts = captured(requests)
            if name:
                assert any(body(name) in text for text in texts), f"Codex did not expand {name}"
            else:
                listings = [text for text in texts if "### Available skills" in text]
                check_catalog(re.findall(r"^- ([a-z0-9-]+):", "\n".join(listings), re.MULTILINE))


def claude(home, project, env, url, requests):
    env.update(ANTHROPIC_API_KEY="fixture-only", ANTHROPIC_BASE_URL=url)
    settings = home / ".claude/settings.json"
    subprocess.run(["python3", str(ROOT / "shared/install-prompt-hook.py"),
                    str(settings), str(MANUAL["unslop"])], check=True, capture_output=True)
    for name in [None, *sorted(MANUAL)]:
        requests.clear()
        subprocess.run(["claude", "--print", "--no-session-persistence", "--strict-mcp-config",
                        "--mcp-config", '{"mcpServers":{}}', "--model", "claude-sonnet-4-5",
                        f"/{name}" if name else "Fix the failing test"],
                       env=env, cwd=project, capture_output=True, timeout=40)
        texts = captured(requests)
        if name:
            assert any(body(name) in text for text in texts), f"Claude did not expand {name}"
        else:
            listings = [text for text in texts if "available for use with the Skill tool:" in text]
            check_catalog(re.findall(r"^- ([a-z0-9-]+):", "\n".join(listings), re.MULTILINE))
            assert any(body("unslop") in text for text in texts), "Standing unslop hook was lost"
            # Explicit unslop must expand without the hook supplying its body.
            settings.unlink()


def opencode(home, project, env, url, requests):
    # OpenCode 2.5.1 finds no offline route to a catalog model such as
    # openai/gpt-4.1, and online it can answer from its hosted free models
    # instead. A custom provider needs no catalog, and disabling the free models
    # keeps a misconfigured fixture from leaving localhost.
    env.update(OPENCODE_DISABLE_FREE_MODELS="true")
    (project / "opencode.json").write_text(json.dumps({
        "model": "fixture/fixture-model",
        "provider": {"fixture": {
            "npm": "@ai-sdk/openai-compatible", "name": "Fixture",
            "options": {"baseURL": url + "/v1", "apiKey": "fixture-only"},
            "models": {"fixture-model": {"name": "Fixture model"}},
        }},
        "plugins": ["-opencode.provider.ollama", "-opencode.provider.lmstudio", "-opencode.provider.vllm"]
    }))
    # Setup loads the baseline through the global instructions list, which an
    # OpenCode 2 beta ignored.
    (home / ".config/opencode/opencode.json").write_text(json.dumps({
        "instructions": [str(ROOT / "instructions/baseline.md")]
    }))
    with process(["opencode", "serve", "--hostname", "127.0.0.1", "--port", "0"], project, env) as child:
        deadline, buffer, base = time.monotonic() + 30, b"", None
        while time.monotonic() < deadline:
            if select.select([child.stdout], [], [], 0.2)[0]:
                chunk = os.read(child.stdout.fileno(), 65536)
                assert chunk, "OpenCode server exited before startup"
                buffer += chunk
                match = re.search(rb"http://127[.]0[.]0[.]1:[0-9]+", buffer)
                if match:
                    base = match[0].decode()
                    break
        assert base, "OpenCode server startup timed out"

        def post(path, payload):
            authorization = base64.b64encode(b"opencode:fixture-only-password").decode()
            request = urllib.request.Request(base + path, json.dumps(payload).encode(),
                {"Content-Type": "application/json", "Authorization": "Basic " + authorization})
            with urllib.request.urlopen(request, timeout=30) as response:
                raw = response.read()
                return json.loads(raw) if raw else None

        for name in [None, *sorted(MANUAL)]:
            requests.clear()
            session = post("/api/session", {"location": {"directory": str(project)},
                                            "title": "Invocation fixture"})["data"]["id"]
            # OpenCode 2.5.1 moved explicit skill activation under experimental.
            if name:
                post(f"/api/experimental/session/{session}/skill", {"id": name, "resume": True})
            else:
                post(f"/api/session/{session}/prompt", {"text": "Fix the failing test", "resume": True})
            texts = captured(requests)
            if name:
                assert any(body(name) in text for text in texts), f"OpenCode did not expand {name}"
            else:
                check_catalog(re.findall(r"<name>([^<]+)</name>", "\n".join(texts)))
                authority = (ROOT / "instructions/authority.md").read_text().strip()
                assert any(authority in text for text in texts), "OpenCode project authority policy was not loaded"
                baseline = (ROOT / "instructions/baseline.md").read_text().strip()
                assert any(baseline in text for text in texts), "OpenCode global instructions were not loaded"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--client", choices=["all", "codex", "claude", "opencode"], default="all")
    args = parser.parse_args()
    clients = ["codex", "claude", "opencode"] if args.client == "all" else [args.client]
    assert MANUAL, "No manual skills found"
    for client in clients:
        if not shutil.which(client):
            parser.error(f"Required CLI is not installed: {client}")
    for client in clients:
        with fixture(client) as (home, project, env), provider() as (url, requests):
            version = subprocess.run([client, "--version"], env=env, cwd=project,
                                     capture_output=True, text=True, check=True).stdout.strip()
            # OpenCode 1.x has neither the session API nor native manual skills.
            major = re.search(r"(\d+)\.\d+", version)
            if client == "opencode" and not (major and int(major[1]) >= 2):
                parser.error(f"OpenCode 2 or newer is required, found: {version}")
            globals()[client](home, project, env, url, requests)
            print(f"{version}: automatic omission and {len(MANUAL)} explicit activations passed")


if __name__ == "__main__":
    main()
