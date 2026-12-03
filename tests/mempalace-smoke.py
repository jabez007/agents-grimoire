#!/usr/bin/env python3
"""Exercise MemPalace installation and MCP registration in isolated homes."""

import json
import hashlib
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import tomllib
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
INSTALLER = ROOT / "mcp/install-mempalace.py"
# MemPalace's stdio server exits after 8 idle hours by default, and clients do
# not restart it, so long-lived sessions lose memory. 0 turns that exit off.
SERVER_ENV = {"ANONYMIZED_TELEMETRY": "false", "MEMPALACE_MCP_IDLE_HOURS": "0"}


class Fixture(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="grimoire-mempalace-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.home, self.bin = self.root / "home space", self.root / "bin"
        self.home.mkdir()
        self.bin.mkdir()
        self.env = dict(os.environ, HOME=str(self.home), PATH=f"{self.bin}:/usr/bin:/bin",
                        INSTALL_LOG=str(self.root / "installs"), SERVER_LOG=str(self.root / "server-starts"))
        for key in ["CODEX_HOME", "PI_CODING_AGENT_DIR", "CLAUDE_CONFIG_DIR", "XDG_STATE_HOME"]:
            self.env.pop(key, None)
        (self.bin / "python3").symlink_to(sys.executable)

    def stub(self, name, body="exit 0"):
        target = self.bin / name
        target.write_text("#!/bin/sh\n" + body + "\n")
        target.chmod(0o755)


class SetupTests(Fixture):
    def setUp(self):
        super().setUp()
        (self.bin / "python3").unlink()
        self.stub("python3", f'''case "$1" in
 */mcp/build-mempalace.py) printf '%s\\n' '/fixture/mempalace-3.12.0+grimoire.1-py3-none-any.whl'; exit 0 ;;
esac
exec {shlex.quote(sys.executable)} "$@"''')
        self.stub("opencode")
        self.stub("npm", "exit 99")
        self.stub("uv", '''
printf '%s\n' "$*" >>"$INSTALL_LOG"
[ "${MEM_INSTALL_FAIL:-0}" = 0 ] || exit 1
mkdir -p "$UV_TOOL_BIN_DIR"
printf '%s\n' '#!/bin/sh' 'test "$1" = --version || exit 99' "echo MemPalace ${MEM_VERSION:-3.12.0+grimoire.1}" >"$UV_TOOL_BIN_DIR/mempalace"
chmod +x "$UV_TOOL_BIN_DIR/mempalace"
[ "${MEM_MISSING_SERVER:-0}" = 0 ] || exit 0
printf '%s\n' '#!/bin/sh' 'echo started >>"$SERVER_LOG"' 'exit 99' >"$UV_TOOL_BIN_DIR/mempalace-mcp"
chmod +x "$UV_TOOL_BIN_DIR/mempalace-mcp"
''')

    def setup(self, *args, success=True):
        result = subprocess.run([str(ROOT / "setup.sh"), *args], env=self.env, cwd=self.root,
                                input="", capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        self.assertFalse((self.root / "server-starts").exists(), "Setup started the memory server")
        return result

    def test_default_does_not_install_or_register(self):
        self.setup("--only=opencode", "none")
        self.assertFalse((self.root / "installs").exists())
        config = json.loads((self.home / ".config/opencode/opencode.json").read_text())
        self.assertNotIn("mempalace", config.get("mcp", {}))

    def test_install_only_and_repeat(self):
        result = self.setup("--install-mempalace", "--only=opencode", "none")
        command = (self.root / "installs").read_text()
        self.assertIn("tool install --upgrade --python", command)
        self.assertIn("--no-python-downloads --default-index https://pypi.org/simple /fixture/mempalace-3.12.0+grimoire.1-py3-none-any.whl", command)
        self.assertIn("Add " + str(self.home / ".local/bin"), result.stdout)
        config = json.loads((self.home / ".config/opencode/opencode.json").read_text())
        self.assertNotIn("mcp", config)
        result = self.setup("--install-mempalace", "--only=opencode", "none")
        self.assertIn("already installed", result.stdout)
        self.assertEqual((self.root / "installs").read_text(), command)
        self.assertFalse((self.home / ".mempalace").exists())
        self.assertFalse((self.home / ".config/mempalace").exists())

    def test_install_and_register_all_clients_without_starting_server(self):
        for cli in ["codex", "claude", "gemini", "agy"]:
            self.stub(cli)
        self.stub("pi", 'echo "pi mcp add <server>"')
        self.setup("--install-mempalace", "--with-mempalace", "none")
        for relative, key in [(".claude.json", "mcpServers"), (".gemini/settings.json", "mcpServers"),
                              (".gemini/config/mcp_config.json", "mcpServers"),
                              (".pi/agent/mcp.json", "mcpServers"), (".config/opencode/opencode.json", "mcp")]:
            entry = json.loads((self.home / relative).read_text())[key]["mempalace"]
            if key == "mcp":
                self.assertEqual(entry["command"], [str(self.home / ".local/bin/mempalace-mcp"), "--transport", "stdio"])
                self.assertEqual(entry["environment"], SERVER_ENV)
            else:
                self.assertEqual(entry["args"], ["--transport", "stdio"])
                self.assertEqual(entry["command"], str(self.home / ".local/bin/mempalace-mcp"))
                self.assertEqual(entry["env"], SERVER_ENV)
        codex = tomllib.loads((self.home / ".codex/config.toml").read_text())
        self.assertEqual(codex["mcp_servers"]["mempalace"]["startup_timeout_sec"], 120)
        self.assertEqual(codex["mcp_servers"]["mempalace"]["env"], SERVER_ENV)
        self.assertFalse((self.home / ".mempalace").exists())

    def test_registration_only_uses_existing_runtime_and_selected_clients(self):
        self.stub("mempalace", 'test "$1" = --version || exit 99\necho "MemPalace 3.12.0+grimoire.1"')
        self.stub("mempalace-mcp", 'echo started >>"$SERVER_LOG"\nexit 99')
        self.stub("codex")
        self.setup("--with-mempalace", "--only=codex", "none")
        self.assertFalse((self.root / "installs").exists())
        self.assertTrue((self.home / ".codex/config.toml").is_file())
        self.assertFalse((self.home / ".config/opencode").exists())

    def test_install_failure_and_incomplete_install_fail_before_client_config(self):
        for variable in ["MEM_INSTALL_FAIL", "MEM_MISSING_SERVER", "MEM_VERSION"]:
            with self.subTest(variable=variable):
                self.env[variable] = "0.0.0" if variable == "MEM_VERSION" else "1"
                self.setup("--install-mempalace", "--with-mempalace", "--only=opencode", "none", success=False)
                self.env.pop(variable)
                self.assertFalse((self.home / ".config/opencode").exists())

    def test_missing_or_incompatible_runtime_and_uv_fail_early(self):
        self.setup("--with-mempalace", "--only=opencode", "none", success=False)
        self.stub("mempalace", 'echo "MemPalace 0.0.0"')
        self.stub("mempalace-mcp", "exit 99")
        self.setup("--with-mempalace", "--only=opencode", "none", success=False)
        (self.bin / "uv").unlink()
        self.setup("--install-mempalace", "--only=opencode", "none", success=False)
        self.assertFalse((self.home / ".config/opencode").exists())

    def test_pi_without_mcp_fails_before_install(self):
        self.stub("pi", 'echo "pi --help"')
        result = self.setup("--install-mempalace", "--with-mempalace", "--only=pi", "none", success=False)
        self.assertIn("native MCP support", result.stderr)
        self.assertFalse((self.root / "installs").exists())

    def test_serena_and_mempalace_coexist(self):
        self.stub("uvx", "exit 99")
        self.setup("--install-mempalace", "--with-mempalace", "--with-serena", "--only=opencode", "none")
        servers = json.loads((self.home / ".config/opencode/opencode.json").read_text())["mcp"]
        self.assertEqual(set(servers), {"serena", "mempalace"})


class ConfigTests(Fixture):
    def configure(self, cli, success=True):
        result = subprocess.run([sys.executable, str(INSTALLER), cli, "/tools with spaces/mempalace-mcp"],
                                env=self.env, cwd=self.root, capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def test_json_preserves_other_entries_symlink_backup_and_repeat(self):
        target = self.home / "dotfiles.json"
        original = b'{"theme":"mine","mcpServers":{"serena":{"command":"custom"}}}'
        target.write_bytes(original)
        path = self.home / ".claude.json"
        path.symlink_to(target)
        self.configure("claude")
        entry = json.loads(target.read_text())["mcpServers"]["mempalace"]
        self.assertEqual(entry["command"], "/tools with spaces/mempalace-mcp")
        self.assertEqual(entry["env"], SERVER_ENV)
        self.assertEqual(json.loads(target.read_text())["theme"], "mine")
        self.assertEqual(json.loads(target.read_text())["mcpServers"]["serena"], {"command": "custom"})
        self.assertTrue(path.is_symlink())
        backups = list(self.home.glob("dotfiles.json.before-mempalace-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original)
        installed = target.read_bytes()
        self.configure("claude")
        self.assertEqual(target.read_bytes(), installed)
        self.assertEqual(len(list(self.home.glob("*.before-mempalace-*"))), 1)

    def test_codex_preserves_toml_and_custom_directories(self):
        self.env["CODEX_HOME"] = str(self.home / "custom codex")
        path = self.home / "custom codex/config.toml"
        path.parent.mkdir()
        original = '# Keep me\nmodel = "custom"\n[mcp_servers.other]\ncommand = "mine"\n'
        path.write_text(original)
        self.configure("codex")
        self.assertTrue(path.read_text().startswith(original))
        self.assertEqual(tomllib.loads(path.read_text())["mcp_servers"]["other"], {"command": "mine"})
        installed = path.read_bytes()
        self.configure("codex")
        self.assertEqual(path.read_bytes(), installed)
        self.env["PI_CODING_AGENT_DIR"] = "~/custom pi"
        self.configure("pi")
        self.assertTrue((self.home / "custom pi/mcp.json").is_file())

    def test_existing_custom_or_remote_entries_are_preserved(self):
        path = self.home / ".claude.json"
        for entry in [{"command": "custom", "disabled": True, "env": {"OTHER": "keep"}},
                      {"type": "http", "url": "https://example.invalid/mcp"}]:
            with self.subTest(entry=entry):
                original = json.dumps({"mcpServers": {"mempalace": entry}})
                path.write_text(original)
                self.assertIn("Preserved existing", self.configure("claude").stdout)
                self.assertEqual(path.read_text(), original)
        self.assertEqual(list(self.home.glob("*.before-mempalace-*")), [])

    def test_empty_json_config_is_treated_as_empty(self):
        # Antigravity can leave a 0-byte mcp_config.json behind.
        path = self.home / ".gemini/config/mcp_config.json"
        path.parent.mkdir(parents=True)
        for original in (b"", b"\n  \n"):
            with self.subTest(original=original):
                path.write_bytes(original)
                self.configure("antigravity")
                self.assertEqual(list(json.loads(path.read_text())["mcpServers"]), ["mempalace"])

    def test_invalid_json_toml_and_entries_are_not_rewritten(self):
        for relative, cli, originals in [
            (".claude.json", "claude", ['{ // comment}', '[]', '{"mcpServers":[]}', '{"mcpServers":{"mempalace":{}}}']),
            (".codex/config.toml", "codex", ['invalid = [', 'mcp_servers = []', 'mcp_servers = {}']),
        ]:
            path = self.home / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            for original in originals:
                with self.subTest(cli=cli, original=original):
                    path.write_text(original)
                    self.configure(cli, success=False)
                    self.assertEqual(path.read_text(), original)

    def test_opencode_jsonc_is_preserved(self):
        path = self.home / ".config/opencode/opencode.jsonc"
        path.parent.mkdir(parents=True)
        path.write_text('{ // keep comments\n}')
        self.configure("opencode", success=False)
        self.assertEqual(path.read_text(), '{ // keep comments\n}')
        self.assertFalse(path.with_suffix(".json").exists())

    def test_opencode_2_config_is_preserved_for_manual_configuration(self):
        path = self.home / ".config/opencode/opencode.json"
        path.parent.mkdir(parents=True)
        original = '{"mcp":{"servers":{"existing":{"type":"local","command":["custom"]}}}}'
        path.write_text(original)
        result = self.configure("opencode", success=False)
        self.assertIn("OpenCode 2 MCP configuration", result.stderr)
        self.assertEqual(path.read_text(), original)


class CaptureTests(Fixture):
    def setUp(self):
        super().setUp()
        self.stub("claude")
        self.stub("codex")
        self.stub("mempalace-mcp", "exit 99")
        self.env.update(FAKE_STORE=str(self.root / "store.json"), FAKE_MINES=str(self.root / "mines.jsonl"))
        runtime = self.bin / "mempalace"
        runtime.write_text(f"#!{sys.executable}\n" + """
import hashlib,json,os,sys,time
from pathlib import Path
if sys.argv[1:]==['--version']:
 print('MemPalace 3.12.0+grimoire.1');sys.exit(0)
index=sys.argv.index('mine');source=Path(sys.argv[index+1])
store=Path(os.environ['FAKE_STORE']);state=json.loads(store.read_text()) if store.exists() else {}
for path in sorted(source.rglob('*.jsonl')) if source.is_dir() else [source]:
 if path.is_symlink():continue
 if path.name==os.environ.get('UNSUPPORTED_FILE'):
  print('Skipping PRIVATE_TRANSCRIPT_MARKER: Codex rollout contains no complete supported conversation; source remains eligible for retry',file=sys.stderr);continue
 if path.name==os.environ.get('FAIL_FILE'):print(os.environ.get('FAIL_STDERR',''),file=sys.stderr);sys.exit(1)
 digest=hashlib.sha256(path.read_bytes()).hexdigest()
 if state.get(str(path))==digest:continue
 ready=os.environ.get('MINE_READY')
 if ready:Path(ready).touch()
 time.sleep(float(os.environ.get('MINE_DELAY','0')))
 with open(os.environ['FAKE_MINES'],'a') as log:log.write(json.dumps({'source':str(path),'args':sys.argv[1:],'digest':digest})+'\\n')
 state[str(path)]=digest;store.write_text(json.dumps(state))
""")
        runtime.chmod(0o755)

    def transcript(self, client, name="session.jsonl"):
        relative = ".claude/projects/example" if client == "claude" else ".codex/sessions/2026/10/21"
        path = self.home / relative / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text('{"type":"user","message":{"role":"user","content":"synthetic conversation"}}\n')
        return path

    def setup(self, client="claude", success=True):
        result = subprocess.run([str(ROOT / "setup.sh"), "--with-mempalace", f"--only={client}", "none"],
                                env=self.env, cwd=self.root, input="", capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def mines(self):
        path = self.root / "mines.jsonl"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def hook(self, source, event="PreCompact", client="claude", extra=None):
        path = self.home / (".claude/settings.json" if client == "claude" else ".codex/hooks.json")
        groups = json.loads(path.read_text())["hooks"][event]
        command = next(handler["command"] for group in groups for handler in group["hooks"]
                       if "# agents-grimoire: mempalace" in handler.get("command", ""))
        result = subprocess.run(["sh", "-c", command], env=self.env, cwd=self.root,
                                input=json.dumps({"transcript_path": str(source), **(extra or {})}),
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(result.stdout), {})

    def session(self, client, cwd, name="session.jsonl"):
        """Write a transcript whose metadata records cwd, as each client does."""
        path = self.transcript(client, name)
        record = (
            {"type": "user", "cwd": str(cwd)}
            if client == "claude"
            else {"type": "session_meta", "payload": {"cwd": str(cwd)}}
        )
        path.write_text(json.dumps(record) + "\n" + path.read_text())
        return path

    def git(self, *args):
        subprocess.run(
            ["git", *args], cwd=self.root, env=self.env, check=True, capture_output=True
        )

    def wing_of(self, source):
        args = next(
            row["args"]
            for row in reversed(self.mines())
            if row["source"] == str(source)
        )
        return args[args.index("--wing") + 1] if "--wing" in args else None

    def test_transcripts_file_into_their_project_wing(self):
        repo = self.root / "Acme-Portal Repo"
        self.git("init", "-q", str(repo))
        self.git(
            "-C",
            str(repo),
            "-c",
            "user.name=t",
            "-c",
            "user.email=t@example.invalid",
            "commit",
            "-q",
            "--allow-empty",
            "-m",
            "init",
        )
        self.git(
            "-C", str(repo), "worktree", "add", "-q", str(self.root / "feature-tree")
        )
        (repo / "addons").mkdir()
        cases = {
            self.session(
                "claude", repo / "addons", "subdirectory.jsonl"
            ): "acme_portal_repo",
            self.session(
                "claude", self.root / "feature-tree", "worktree.jsonl"
            ): "acme_portal_repo",
            self.session(
                "claude", self.root / "gone" / ".claude/worktrees/x", "gone.jsonl"
            ): "gone",
            self.session("claude", self.home, "home.jsonl"): {
                "darwin": "mac",
                "win32": "windows",
            }.get(sys.platform, "linux")
            + "_workstation",
            self.transcript("claude", "no-cwd.jsonl"): None,
        }
        self.setup()
        for source, wing in cases.items():
            with self.subTest(source=source.name):
                self.assertEqual(self.wing_of(source), wing)
        codex = self.session("codex", repo, "rollout.jsonl")
        self.setup("codex")
        self.assertEqual(self.wing_of(codex), "acme_portal_repo")
        hooked = self.session("claude", repo, "hooked.jsonl")
        self.hook(hooked)
        self.assertEqual(self.wing_of(hooked), "acme_portal_repo")

    def test_capture_log_records_time_outcome_and_error_type(self):
        source = self.session("claude", self.home)
        self.setup()
        state = self.home / ".local/state/agents-grimoire/mempalace"
        source.write_text(source.read_text() + "PRIVATE_TRANSCRIPT_MARKER new turn\n")
        self.env.update(
            FAIL_FILE=source.name,
            FAIL_STDERR="purge failed (InternalError('PRIVATE_TRANSCRIPT_MARKER'))",
        )
        self.hook(source)
        entries = [
            json.loads(line)
            for line in (state / "capture.log").read_text().splitlines()
        ]
        imported = [entry for entry in entries if entry["status"] == "imported"]
        self.assertEqual([entry["source"] for entry in imported], [source.name])
        self.assertTrue(imported[0]["wing"].endswith("_workstation"))
        failed = [entry for entry in entries if entry.get("errors")]
        self.assertEqual(failed[0]["errors"], ["InternalError"])
        self.assertEqual(failed[0]["exit"], 1)
        for entry in entries:
            self.assertRegex(entry["time"], r"^\d{4}-\d\d-\d\dT")
        self.assertNotIn(
            "PRIVATE_TRANSCRIPT_MARKER", (state / "capture.log").read_text()
        )

    def test_only_claude_merges_hooks_and_backfills_only_claude(self):
        claude = self.transcript("claude")
        codex = self.transcript("codex")
        codex_hooks = self.home / ".codex/hooks.json"
        original_codex = '{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"personal"}]}]}}'
        codex_hooks.write_text(original_codex)
        settings = self.home / ".claude/settings.json"
        settings.write_text('{"theme":"keep","hooks":{"Stop":[{"matcher":"*","hooks":[{"type":"prompt","prompt":"personal"}]}]}}')
        before = claude.read_bytes(), codex.read_bytes()
        self.setup()
        config = json.loads(settings.read_text())
        self.assertEqual(config["theme"], "keep")
        self.assertEqual(config["hooks"]["Stop"][0]["hooks"][0]["prompt"], "personal")
        self.assertIn("agents-grimoire: unslop", config["hooks"]["UserPromptSubmit"][-1]["hooks"][0]["command"])
        self.assertEqual(codex_hooks.read_text(), original_codex)
        self.assertFalse((self.home / ".codex/config.toml").exists())
        self.assertEqual([row["source"] for row in self.mines()], [str(claude)])
        self.assertEqual((claude.read_bytes(), codex.read_bytes()), before)
        installed = settings.read_bytes()
        self.setup()
        self.assertEqual(settings.read_bytes(), installed)
        self.assertEqual(len(self.mines()), 1)

    def test_codex_imports_sessions_and_archives_without_touching_claude(self):
        current = self.transcript("codex")
        archive = self.home / ".codex/archived_sessions/old.jsonl"
        archive.parent.mkdir()
        archive.write_text(current.read_text() + "archived\n")
        self.transcript("claude")
        result = self.setup("codex")
        self.assertIn("review and trust", result.stdout)
        self.assertEqual({row["source"] for row in self.mines()}, {str(current), str(archive)})
        self.assertFalse((self.home / ".claude/settings.json").exists())
        current.write_text(current.read_text() + "changed\n")
        self.hook(current, client="codex")
        self.assertEqual(len(self.mines()), 3)

    def test_empty_hook_settings_are_treated_as_empty(self):
        hooks = self.home / ".codex/hooks.json"
        hooks.parent.mkdir(parents=True)
        hooks.write_bytes(b"")
        self.setup("codex")
        self.assertIn("PreCompact", json.loads(hooks.read_text())["hooks"])

    def test_partial_import_failure_resumes_without_duplicate_successes(self):
        first = self.transcript("claude", "a.jsonl")
        last = self.transcript("claude", "z.jsonl")
        self.env["FAIL_FILE"] = "z.jsonl"
        self.setup(success=False)
        self.assertEqual([row["source"] for row in self.mines()], [str(first)])
        self.env.pop("FAIL_FILE")
        self.setup()
        self.assertEqual([row["source"] for row in self.mines()], [str(first), str(last)])

    def test_failed_hook_does_not_block_client_and_next_event_retries(self):
        source = self.transcript("claude")
        self.setup()
        source.write_text(source.read_text() + "PRIVATE_TRANSCRIPT_MARKER new turn\n")
        self.env["FAIL_FILE"] = source.name
        self.hook(source)
        self.assertEqual(len(self.mines()), 1)
        state = self.home / ".local/state/agents-grimoire/mempalace"
        self.assertTrue(list((state / "pending").glob("*.pending")))
        log = (state / "capture.log").read_text()
        self.assertIn("failed", log)
        self.assertNotIn("PRIVATE_TRANSCRIPT_MARKER", log)
        self.env.pop("FAIL_FILE")
        self.hook(source)
        self.assertEqual(len(self.mines()), 2)
        self.assertFalse(list((state / "pending").glob("*.pending")))

    def test_setup_skips_unsupported_transcripts_and_imports_the_rest(self):
        # An unsupported transcript sorts first so the import must continue past it.
        unsupported = self.transcript("codex", "a.jsonl")
        supported = self.transcript("codex", "z.jsonl")
        self.env["UNSUPPORTED_FILE"] = unsupported.name
        result = self.setup("codex")
        self.assertIn("Skipped 1 codex transcript", result.stdout)
        self.assertNotIn("PRIVATE_TRANSCRIPT_MARKER", result.stdout + result.stderr)
        self.assertEqual([row["source"] for row in self.mines()], [str(supported)])
        log = self.home / ".local/state/agents-grimoire/mempalace/capture.log"
        entries = [json.loads(line) for line in log.read_text().splitlines()]
        self.assertEqual(
            [(entry["status"].split(";")[0], entry["source"]) for entry in entries],
            [("unsupported transcript", unsupported.name), ("imported", supported.name)],
        )
        self.env.pop("UNSUPPORTED_FILE")
        self.setup("codex")
        self.assertEqual([row["source"] for row in self.mines()], [str(supported), str(unsupported)])

    def test_unsupported_hook_stays_pending_without_logging_content(self):
        source = self.transcript("codex")
        self.setup("codex")
        source.write_text(source.read_text() + "new turn\n")
        self.env["UNSUPPORTED_FILE"] = source.name
        self.hook(source, client="codex")
        state = self.home / ".local/state/agents-grimoire/mempalace"
        self.assertTrue(list((state / "pending").glob("*.pending")))
        self.assertNotIn("PRIVATE_TRANSCRIPT_MARKER", (state / "capture.log").read_text())
        self.env.pop("UNSUPPORTED_FILE")
        self.hook(source, client="codex")
        self.assertFalse(list((state / "pending").glob("*.pending")))

    def test_agent_transcripts_are_excluded_from_setup_and_hooks(self):
        own = self.transcript("codex")
        agent = self.transcript("codex", "agent.jsonl")
        agent.write_text(json.dumps({"type": "session_meta", "payload": {
            "source": {"subagent": {"other": "guardian"}}}}) + "\n" +
            json.dumps({"type": "session_meta", "payload": {"source": "cli"}}) + "\n")
        claude_agent = self.home / ".claude/projects/example/session/subagents/agent.jsonl"
        claude_agent.parent.mkdir(parents=True)
        claude_agent.write_text(own.read_text())
        self.setup("codex")
        self.setup("claude")
        self.assertEqual([row["source"] for row in self.mines()], [str(own)])
        self.hook(agent, client="codex")
        self.hook(claude_agent, client="claude")
        self.assertEqual([row["source"] for row in self.mines()], [str(own)])

    def test_precompact_ignores_other_clients_and_symlinks(self):
        own = self.transcript("claude")
        other = self.transcript("codex")
        self.setup()
        other.write_text(other.read_text() + "changed\n")
        link = own.parent / "link.jsonl"
        link.symlink_to(other)
        self.hook(other)
        self.hook(link)
        self.assertEqual(len(self.mines()), 1)
        own.write_text(own.read_text() + "new turn\n")
        self.hook(own, extra={"stop_hook_active": True})
        self.assertEqual(len(self.mines()), 1)
        self.hook(own)
        self.assertEqual(len(self.mines()), 2)

    def test_async_stop_and_session_end_drain_newer_transcript_content(self):
        source = self.transcript("claude")
        self.setup()
        source.write_text(source.read_text() + "first update\n")
        self.env.update(MINE_DELAY="0.25", MINE_READY=str(self.root / "ready"))
        self.hook(source, "Stop")
        deadline = time.monotonic() + 5
        while not (self.root / "ready").exists() and time.monotonic() < deadline:
            time.sleep(0.02)
        self.assertTrue((self.root / "ready").exists())
        source.write_text(source.read_text() + "last update\n")
        self.hook(source, "SessionEnd")
        expected = hashlib.sha256(source.read_bytes()).hexdigest()
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if self.mines()[-1]["digest"] == expected:
                break
            time.sleep(0.02)
        self.assertEqual(self.mines()[-1]["digest"], expected)

    def test_custom_claude_profile_and_palace_arguments(self):
        profile = self.home / "claude profile"
        transcript = profile / "projects/test/custom.jsonl"
        transcript.parent.mkdir(parents=True)
        transcript.write_text("synthetic profile\n")
        self.env["CLAUDE_CONFIG_DIR"] = str(profile)
        entry = {"command": str(self.bin / "mempalace-mcp"),
                 "args": ["--palace", str(self.root / "custom palace"), "--backend", "sqlite_exact"]}
        (profile / ".claude.json").write_text(json.dumps({"mcpServers": {"mempalace": entry}}))
        self.transcript("claude")
        self.setup()
        self.assertTrue((profile / "settings.json").is_file())
        self.assertEqual([row["source"] for row in self.mines()], [str(transcript)])
        self.assertEqual(self.mines()[0]["args"][:4], entry["args"])

    def test_disabled_and_remote_entries_do_not_import(self):
        self.transcript("claude")
        path = self.home / ".claude.json"
        path.write_text(json.dumps({"mcpServers": {"mempalace": {"command": "custom", "disabled": True}}}))
        self.assertIn("disabled", self.setup().stdout)
        self.assertEqual(self.mines(), [])
        path.write_text(json.dumps({"mcpServers": {"mempalace": {"url": "https://example.invalid/mcp"}}}))
        self.assertIn("custom/remote", self.setup(success=False).stderr)
        self.assertEqual(self.mines(), [])

    def test_invalid_personal_hooks_are_not_rewritten(self):
        source = self.transcript("codex")
        path = self.home / ".codex/hooks.json"
        original = '{"hooks":{"Stop":"invalid"}}'
        path.write_text(original)
        self.setup("codex", success=False)
        self.assertEqual(path.read_text(), original)
        self.assertEqual(self.mines(), [])


if __name__ == "__main__":
    unittest.main()
