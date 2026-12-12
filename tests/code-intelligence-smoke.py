#!/usr/bin/env python3
"""Exercise code intelligence setup in isolated homes without network access."""

from contextlib import ExitStack
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import unittest
from unittest.mock import patch
import urllib.error


ROOT = Path(__file__).resolve().parents[1]
INSTALLER = ROOT / "mcp/install-codebase-memory.py"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "mcp"))
SPEC = importlib.util.spec_from_file_location("install_codebase_memory", INSTALLER)
CBM = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CBM)


def archive(version="0.12.1", exit_code=0, name="codebase-memory-mcp", kind=tarfile.REGTYPE):
    script = (
        '#!/bin/sh\nif [ "$1" != --version ]; then\n'
        'echo started >>"$HOME/server-starts"\nexit 99\nfi\n'
        f'echo "codebase-memory-mcp {version}"\nexit {exit_code}\n'
    ).encode()
    output = io.BytesIO()
    with tarfile.open(fileobj=output, mode="w:gz") as package:
        member = tarfile.TarInfo(name)
        member.type, member.linkname = kind, "elsewhere"
        member.size = len(script) if kind == tarfile.REGTYPE else 0
        package.addfile(member, io.BytesIO(script) if member.size else None)
    return output.getvalue()


class Fixture(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="grimoire-code-intelligence-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.home, self.bin = self.root / "home space", self.root / "bin"
        self.home.mkdir()
        self.bin.mkdir()
        self.env = dict(os.environ, HOME=str(self.home), PATH=f"{self.bin}:/usr/bin:/bin",
                        INSTALL_LOG=str(self.root / "install.log"))
        for key in ("CODEX_HOME", "PI_CODING_AGENT_DIR", "PI_POLY_PROFILE", "CLAUDE_CONFIG_DIR"):
            self.env.pop(key, None)

    def stub(self, name, body="exit 0"):
        path = self.bin / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)
        return path

    def runtime(self, target=None, version="0.12.1"):
        target = target or self.bin / "codebase-memory-mcp"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(f'#!/bin/sh\ntest "$1" = --version || exit 99\necho codebase-memory-mcp {version}\n')
        target.chmod(0o755)
        return target


class RuntimeTests(Fixture):
    def setUp(self):
        super().setUp()
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        self.stack.enter_context(patch.dict(os.environ, self.env))
        self.stack.enter_context(patch.object(CBM.platform, "system", return_value="Linux"))
        self.stack.enter_context(patch.object(CBM.platform, "machine", return_value="x86_64"))
        self.stack.enter_context(patch("sys.stdout", new_callable=io.StringIO))
        self.target = self.home / ".local/bin/codebase-memory-mcp"

    def download(self, payload=None):
        payload = payload or archive()
        self.stack.enter_context(patch.object(CBM, "CHECKSUMS", {
            "linux-amd64-portable": hashlib.sha256(payload).hexdigest(),
        }))
        return self.stack.enter_context(patch.object(CBM.urllib.request, "urlopen",
                                                    side_effect=lambda *a, **k: io.BytesIO(payload)))

    def test_install_upgrade_and_rerun_use_pinned_portable_archive(self):
        self.runtime(self.target, "0.0.0")
        request = self.download()
        with patch.dict(os.environ, CBM_DOWNLOAD_URL="https://example.invalid/latest"):
            CBM.install_runtime(self.target.parent)
        self.assertTrue(CBM.has_pinned_version(self.target))
        request.assert_called_once_with(f"{CBM.RELEASE_URL}/codebase-memory-mcp-linux-amd64-portable.tar.gz", timeout=45)
        installed = self.target.read_bytes()
        CBM.install_runtime(self.target.parent)
        self.assertEqual(request.call_count, 1)
        self.assertEqual(self.target.read_bytes(), installed)
        self.assertEqual(list(self.target.parent.iterdir()), [self.target])
        self.assertFalse((self.home / "server-starts").exists())

    def test_checksum_failure_never_executes_download_and_preserves_old_binary(self):
        original = self.runtime(self.target, "0.0.0").read_bytes()
        self.download()
        with patch.object(CBM, "CHECKSUMS", {"linux-amd64-portable": "0" * 64}):
            with self.assertRaisesRegex(ValueError, "checksum mismatch"):
                CBM.install_runtime(self.target.parent)
        self.assertFalse((self.root / "install.log").exists())
        self.assertEqual(self.target.read_bytes(), original)

    def test_failed_download_preserves_binary(self):
        original = self.runtime(self.target, "0.0.0").read_bytes()
        with patch.object(CBM.urllib.request, "urlopen", side_effect=urllib.error.URLError("offline")):
            with self.assertRaises(OSError):
                CBM.install_runtime(self.target.parent)
        self.assertEqual(self.target.read_bytes(), original)

    def test_wrong_version_and_failed_commands_preserve_binary_and_clean_stage(self):
        original = self.runtime(self.target, "0.0.0").read_bytes()
        for version, status in (("0.0.0", 0), ("0.12.1", 1)):
            with self.subTest(version=version, status=status):
                self.download(archive(version, status))
                with self.assertRaisesRegex(ValueError, "version verification"):
                    CBM.install_runtime(self.target.parent)
                self.assertEqual(self.target.read_bytes(), original)
                self.assertEqual(list(self.target.parent.iterdir()), [self.target])

    def test_archive_paths_and_links_are_not_extracted(self):
        for name, kind in (("../codebase-memory-mcp", tarfile.REGTYPE), ("codebase-memory-mcp", tarfile.SYMTYPE)):
            with self.subTest(name=name, kind=kind):
                self.download(archive(name=name, kind=kind))
                with self.assertRaisesRegex(ValueError, "one regular"):
                    CBM.install_runtime(self.target.parent)
                self.assertFalse(self.target.exists())
        self.assertFalse((self.home / ".local/codebase-memory-mcp").exists())

    def test_release_assets_cover_supported_platforms(self):
        for system in ("Linux", "Darwin"):
            for machine in ("x86_64", "amd64", "arm64", "aarch64"):
                with self.subTest(system=system, machine=machine), \
                     patch.object(CBM.platform, "system", return_value=system), \
                     patch.object(CBM.platform, "machine", return_value=machine):
                    name, checksum = CBM.release_asset()
                    self.assertEqual("portable" in name, system == "Linux")
                    self.assertEqual(len(checksum), 64)

    def test_macos_signing_failure_preserves_existing_binary(self):
        original = self.runtime(self.target, "0.0.0").read_bytes()
        payload = archive()
        self.download(payload)
        run = subprocess.run

        def fail_signing(command, **kwargs):
            if command[0] == "codesign":
                raise subprocess.CalledProcessError(1, command)
            return run(command, **kwargs)

        with patch.object(CBM.platform, "system", return_value="Darwin"), \
             patch.object(CBM, "CHECKSUMS", {"darwin-amd64": hashlib.sha256(payload).hexdigest()}), \
             patch.object(CBM.subprocess, "run", side_effect=fail_signing):
            with self.assertRaises(subprocess.CalledProcessError):
                CBM.install_runtime(self.target.parent)
        self.assertEqual(self.target.read_bytes(), original)
        self.assertEqual(list(self.target.parent.iterdir()), [self.target])

    def test_unsupported_platform_fails_before_download(self):
        with patch.object(CBM.platform, "system", return_value="Windows"), \
             patch.object(CBM.urllib.request, "urlopen") as request:
            with self.assertRaisesRegex(ValueError, "Unsupported"):
                CBM.install_runtime(self.target.parent)
            request.assert_not_called()

    def test_version_check_rejects_suffixes_and_failed_commands(self):
        for version in ("0.12.10", "0.12.1-dev", "unrelated 0.12.1"):
            with self.subTest(version=version):
                self.assertFalse(CBM.has_pinned_version(self.runtime(self.target, version)))
        self.target.write_text("#!/bin/sh\necho codebase-memory-mcp 0.12.1\nexit 1\n")
        self.assertFalse(CBM.has_pinned_version(self.target))
        self.assertTrue(CBM.has_pinned_version(self.runtime(self.target, "v0.12.1")))


class SetupTests(Fixture):
    def setUp(self):
        super().setUp()
        self.stub("opencode")
        self.stub("uvx", 'echo started >>"$HOME/server-starts"\nexit 99')
        self.stub("uv", '''
printf '%s\\n' "$*" >>"$HOME/serena-install.log"
[ "${SERENA_TEST_FAIL:-0}" = 0 ] || exit 1
mkdir -p "$UV_TOOL_BIN_DIR"
cat >"$UV_TOOL_BIN_DIR/serena" <<'SERENA'
#!/bin/sh
test "$SERENA_USAGE_REPORTING" = false || exit 98
test -n "${SERENA_HOME:-}" || exit 97
mkdir -p "$SERENA_HOME/memories/global"
if [ "$1" = --version ]; then
  if [ "${SERENA_TEST_VERSION_FAIL:-0}" != 0 ]; then
    echo 'Version verification output'
    echo 'Serena version import failed: missing dependency' >&2
    exit 1
  fi
  echo "Serena ${SERENA_TEST_VERSION:-2.0.0}"
elif [ "$1 $2" = 'start-mcp-server --help' ]; then
  if [ "${SERENA_TEST_HELP_FAIL:-0}" != 0 ]; then
    echo 'Help verification output'
    echo 'Serena help import failed: missing dependency' >&2
    exit 1
  fi
  echo 'Usage: serena start-mcp-server'
else
  echo started >>"$HOME/server-starts"
  exit 99
fi
SERENA
chmod +x "$UV_TOOL_BIN_DIR/serena"
''')
        self.stub("npm", "exit 99")
        # Replace only the release download with a tiny executable archive.
        # Setup, checksums, atomic installation, and registration run normally.
        payload = archive(version="${CBM_TEST_VERSION:-0.12.1}")
        shim = self.bin / "python3"
        shim.write_text(f'''#!{sys.executable}
import importlib.util
import io
import os
from pathlib import Path
import sys
import urllib.error
if len(sys.argv) > 2 and Path(sys.argv[1]).name == "install-codebase-memory.py" and sys.argv[2] == "--install":
    sys.path.insert(0, str(Path(sys.argv[1]).parent))
    spec = importlib.util.spec_from_file_location("installer", sys.argv[1])
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    module.platform.system = lambda: "Linux"
    asset, _ = module.release_asset()
    module.CHECKSUMS = {{asset.removeprefix("codebase-memory-mcp-").removesuffix(".tar.gz"): {hashlib.sha256(payload).hexdigest()!r}}}
    def download(url, **kwargs):
        assert url == module.RELEASE_URL + "/" + asset
        if os.environ.get("CBM_TEST_FAIL") == "1":
            raise urllib.error.URLError("offline")
        with open(os.environ["INSTALL_LOG"], "a") as log:
            log.write(url + "\\n")
        return io.BytesIO({payload!r})
    module.urllib.request.urlopen = download
    sys.argv = sys.argv[1:]
    module.main()
else:
    os.execv({sys.executable!r}, [{sys.executable!r}, *sys.argv[1:]])
''')
        shim.chmod(0o755)

    def setup(self, *args, success=True):
        result = subprocess.run([str(ROOT / "setup.sh"), *args], env=self.env, cwd=self.root,
                                input="", capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        self.assertFalse((self.home / "server-starts").exists(), "Setup started an MCP server")
        return result

    def test_default_does_not_install_or_register(self):
        self.setup("--only=opencode", "none")
        self.assertFalse((self.root / "install.log").exists())
        self.assertFalse((self.home / "serena-install.log").exists())
        config = json.loads((self.home / ".config/opencode/opencode.json").read_text())
        self.assertNotIn("codebase-memory", config.get("mcp", {}))
        self.assertNotIn("serena", config.get("mcp", {}))

    def test_bundle_installs_and_registers_both_and_reruns_without_duplicates(self):
        self.setup("--install-code-intelligence-tools", "--only=opencode", "none")
        path = self.home / ".config/opencode/opencode.json"
        config = json.loads(path.read_text())
        self.assertEqual(set(config["mcp"]), {"serena", "codebase-memory"})
        command = config["mcp"]["codebase-memory"]["command"]
        self.assertEqual(command, [str(self.home / ".local/bin/codebase-memory-mcp")])
        serena = config["mcp"]["serena"]["command"]
        self.assertEqual(serena[:2], [str(self.home / ".local/bin/serena"), "start-mcp-server"])
        self.assertNotIn("--from", serena)
        self.assertTrue((self.home / ".local/bin/serena").is_file())
        installed = (self.home / "serena-install.log").read_text()
        self.assertIn("tool install --python", installed)
        self.assertIn("--no-python-downloads --no-config --default-index https://pypi.org/simple", installed)
        self.assertIn("git+https://github.com/oraios/serena@4c4268f9c0adf8743a75e6dda2ef1fa635f34cc3", installed)
        original, log = path.read_bytes(), (self.root / "install.log").read_bytes()
        self.setup("--install-code-intelligence-tools", "--with-serena", "--install-codebase-memory",
                   "--with-codebase-memory", "--only=opencode", "none")
        self.assertEqual(path.read_bytes(), original)
        self.assertEqual((self.root / "install.log").read_bytes(), log)
        self.assertFalse((self.root / ".serena").exists())
        self.assertFalse((self.home / ".serena").exists())
        self.assertFalse((self.home / ".cache/codebase-memory-mcp").exists())

    def test_bundle_installs_serena_without_uvx(self):
        (self.bin / "uvx").unlink()
        self.setup("--install-code-intelligence-tools", "--only=opencode", "none")
        self.assertTrue((self.home / ".local/bin/serena").is_file())
        self.assertTrue((self.home / ".local/bin/codebase-memory-mcp").is_file())

    def test_standalone_serena_install_and_registration(self):
        self.stub("pi", "exit 99")
        self.setup("--install-serena", "--only=pi", "none")
        self.assertTrue((self.home / ".local/bin/serena").is_file())
        self.assertFalse((self.home / ".pi/agent/mcp.json").exists())
        self.assertFalse((self.root / "install.log").exists())
        self.setup("--install-serena", "--with-serena", "--only=opencode", "none")
        servers = json.loads((self.home / ".config/opencode/opencode.json").read_text())["mcp"]
        self.assertEqual(set(servers), {"serena"})
        self.assertEqual(servers["serena"]["command"][0], str(self.home / ".local/bin/serena"))

    def test_serena_install_or_verification_failure_prevents_registration(self):
        for key, value in (("SERENA_TEST_FAIL", "1"), ("SERENA_TEST_VERSION", "0.0.0"), ("SERENA_TEST_HELP_FAIL", "1")):
            with self.subTest(key=key):
                self.env[key] = value
                self.setup("--install-code-intelligence-tools", "--only=opencode", "none", success=False)
                self.env.pop(key)
                self.assertFalse((self.root / "install.log").exists())
                self.assertFalse((self.home / ".config/opencode").exists())

    def test_serena_verification_failures_show_stdout_and_stderr(self):
        for variable, diagnostic, output in (
            ("SERENA_TEST_VERSION_FAIL", "Serena version import failed: missing dependency", "Version verification output"),
            ("SERENA_TEST_HELP_FAIL", "Serena help import failed: missing dependency", "Help verification output"),
        ):
            with self.subTest(variable=variable):
                self.env[variable] = "1"
                result = self.setup("--install-code-intelligence-tools", "--only=opencode", "none", success=False)
                self.env.pop(variable)
                self.assertIn("Cannot set up Serena", result.stderr)
                self.assertIn(diagnostic, result.stderr)
                self.assertIn(output, result.stderr)
                self.assertFalse((self.root / "install.log").exists())
                self.assertFalse((self.home / ".config/opencode").exists())

    def test_bundle_rejects_existing_entry_without_transport(self):
        self.stub("claude")
        path = self.home / ".claude.json"
        path.write_text(json.dumps({"mcpServers": {"codebase-memory": {"enabled": True}}}))
        result = self.setup("--install-code-intelligence-tools", "--only=claude", "none", success=False)
        self.assertIn("existing codebase-memory entry is invalid", result.stderr)
        self.assertNotIn("Code intelligence setup complete", result.stdout)
        self.assertEqual(json.loads(path.read_text())["mcpServers"]["codebase-memory"], {"enabled": True})

    def test_bundle_registers_every_client_but_gemini(self):
        for cli in ("codex", "claude", "gemini", "agy"):
            self.stub(cli)
        self.stub("pi", 'echo "pi mcp add <server>"')
        self.setup("--install-code-intelligence-tools", "none")
        # Setup no longer configures Gemini CLI, even when it is installed.
        self.assertFalse((self.home / ".gemini/settings.json").exists())
        for name, key in ((".claude.json", "mcpServers"),
                          (".gemini/config/mcp_config.json", "mcpServers"),
                          (".config/opencode/opencode.json", "mcp"), (".pi/agent/mcp.json", "mcpServers")):
            self.assertEqual(set(json.loads((self.home / name).read_text())[key]), {"serena", "codebase-memory"})
        codex = tomllib.loads((self.home / ".codex/config.toml").read_text())
        self.assertEqual(set(codex["mcp_servers"]), {"serena", "codebase-memory"})

    def test_only_selection_and_custom_codex_home(self):
        self.stub("codex")
        self.env["CODEX_HOME"] = str(self.root / "custom codex")
        self.setup("--install-code-intelligence-tools", "--only=codex", "none")
        config = tomllib.loads((self.root / "custom codex/config.toml").read_text())
        self.assertIn("codebase-memory", config["mcp_servers"])
        self.assertFalse((self.home / ".config/opencode").exists())
        self.assertFalse((self.home / ".codex/config.toml").exists())

    def test_skip_selection_does_not_probe_or_configure_pi(self):
        self.stub("pi", "exit 99")
        self.setup("--install-code-intelligence-tools", "--skip=pi", "none")
        self.assertFalse((self.home / ".pi").exists())
        self.assertTrue((self.home / ".config/opencode/opencode.json").exists())

    def test_install_only_does_not_register_or_require_native_pi_mcp(self):
        self.stub("pi", "exit 99")
        self.setup("--install-codebase-memory", "--only=pi", "none")
        self.assertFalse((self.home / ".pi/agent/mcp.json").exists())
        self.assertTrue((self.home / ".local/bin/codebase-memory-mcp").exists())

    def test_registration_only_uses_existing_runtime_without_uvx_or_downloads(self):
        executable = self.runtime()
        (self.bin / "uvx").unlink()
        self.env["PI_CODING_AGENT_DIR"] = "~/custom pi"
        self.stub("pi", 'echo "pi mcp add <server>"')
        self.setup("--with-codebase-memory", "--only=pi", "none")
        config = json.loads((self.home / "custom pi/mcp.json").read_text())
        self.assertEqual(config["mcpServers"]["codebase-memory"]["command"], str(executable))
        self.assertNotIn("serena", config["mcpServers"])
        self.assertFalse((self.root / "install.log").exists())
        self.assertFalse((self.home / ".config/opencode").exists())

    def test_missing_uv_or_native_pi_support_fails_before_download(self):
        (self.bin / "uv").unlink()
        self.setup("--install-code-intelligence-tools", "--only=opencode", "none", success=False)
        self.assertFalse((self.root / "install.log").exists())
        self.stub("uv", "exit 99")
        self.stub("pi", "exit 99")
        self.setup("--install-code-intelligence-tools", "--only=pi", "none", success=False)
        self.assertFalse((self.root / "install.log").exists())
        self.assertFalse((self.home / ".pi").exists())
        self.assertFalse((self.home / "serena-install.log").exists())

    def test_missing_runtime_and_install_failures_do_not_configure_clients(self):
        self.setup("--with-codebase-memory", "--only=opencode", "none", success=False)
        for key, value in (("CBM_TEST_FAIL", "1"), ("CBM_TEST_VERSION", "0.0.0")):
            with self.subTest(key=key):
                self.env[key] = value
                self.setup("--install-code-intelligence-tools", "--only=opencode", "none", success=False)
                self.env.pop(key)
                self.assertFalse((self.home / ".config/opencode").exists())


class ConfigTests(Fixture):
    def install(self, cli, success=True):
        result = subprocess.run([sys.executable, str(INSTALLER), cli, "/tools with spaces/codebase-memory-mcp"],
                                env=self.env, capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def test_existing_invalid_transport_is_rejected_without_writes(self):
        formats = (
            ("claude", ".claude.json", "mcpServers"),
            ("antigravity", ".gemini/config/mcp_config.json", "mcpServers"),
            ("pi", ".pi/agent/mcp.json", "mcpServers"),
            ("codex", ".codex/config.toml", "mcp_servers"),
            ("opencode", ".config/opencode/opencode.json", "mcp"),
        )
        for cli, name, key in formats:
            path = self.home / name
            path.parent.mkdir(parents=True, exist_ok=True)
            invalid = [{"enabled": True}, {"command": " "}, {"command": []},
                       {"command": 123}, {"url": ""}, {"url": 123},
                       {"command": "custom", "args": [1]}]
            if cli == "opencode":
                invalid += [{"type": "local", "command": []},
                            {"type": "local", "command": [" "]},
                            {"type": "local", "command": ["custom", 1]},
                            {"type": "remote", "url": " "}]
            for entry in invalid:
                with self.subTest(cli=cli, entry=entry):
                    if cli == "codex":
                        from shared.client_config import toml_value

                        original = '[mcp_servers.codebase-memory]\n' + ''.join(
                            f'{field} = {toml_value(value)}\n' for field, value in entry.items()
                        )
                    else:
                        original = json.dumps({key: {"codebase-memory": entry}})
                    path.write_text(original)
                    result = self.install(cli, success=False)
                    self.assertIn("existing codebase-memory entry is invalid", result.stderr)
                    self.assertEqual(path.read_text(), original)
                    self.assertEqual(list(path.parent.glob("*.before-codebase-memory-*")), [])

    def test_existing_valid_local_and_remote_transports_are_preserved(self):
        for cli, name, key, entries in (
            ("claude", ".claude.json", "mcpServers", [
                {"command": "custom", "args": [""], "disabled": True},
                {"type": "http", "url": "https://example.invalid/mcp"},
                {"type": "sse", "url": "https://example.invalid/events"},
            ]),
            ("antigravity", ".gemini/config/mcp_config.json", "mcpServers", [
                {"url": "https://example.invalid/mcp"},
                # Antigravity still accepts its legacy key for a remote server.
                {"serverUrl": "https://example.invalid/mcp"},
            ]),
            ("opencode", ".config/opencode/opencode.json", "mcp", [
                {"type": "local", "command": ["custom", ""], "enabled": False},
                {"type": "remote", "url": "https://example.invalid/mcp", "enabled": False},
            ]),
        ):
            path = self.home / name
            path.parent.mkdir(parents=True, exist_ok=True)
            for entry in entries:
                with self.subTest(cli=cli, entry=entry):
                    original = json.dumps({key: {"codebase-memory": entry}})
                    path.write_text(original)
                    self.assertIn("Preserved existing", self.install(cli).stdout)
                    self.assertEqual(path.read_text(), original)
                    self.assertEqual(list(path.parent.glob("*.before-codebase-memory-*")), [])

    def test_preserves_json_symlinks_other_servers_and_existing_disabled_entry(self):
        target = self.home / "dotfiles.json"
        original = b'{"theme":"personal","mcpServers":{"other":{"command":"custom"}}}'
        target.write_bytes(original)
        path = self.home / ".claude.json"
        path.symlink_to(target)
        self.install("claude")
        self.assertTrue(path.is_symlink())
        config = json.loads(target.read_text())
        self.assertEqual(config["theme"], "personal")
        self.assertEqual(config["mcpServers"]["other"], {"command": "custom"})
        self.assertEqual(config["mcpServers"]["codebase-memory"]["args"], [])
        backups = list(self.home.glob("dotfiles.json.before-codebase-memory-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original)
        config["mcpServers"]["codebase-memory"] = {"command": "personal", "disabled": True}
        target.write_text(json.dumps(config))
        original = target.read_bytes()
        self.install("claude")
        self.assertEqual(target.read_bytes(), original)
        self.assertEqual(len(list(self.home.glob("dotfiles.json.before-codebase-memory-*"))), 1)

    def test_codex_keeps_comments_and_other_tables_and_reruns_without_backups(self):
        path = self.home / ".codex/config.toml"
        path.parent.mkdir()
        original = '# Keep this\nmodel = "personal"\n[mcp_servers.other]\ncommand = "custom"'
        path.write_text(original)
        self.install("codex")
        self.assertTrue(path.read_text().startswith(original))
        config = tomllib.loads(path.read_text())
        self.assertEqual(config["mcp_servers"]["other"]["command"], "custom")
        self.assertEqual(config["mcp_servers"]["codebase-memory"]["startup_timeout_sec"], 120)
        installed = path.read_bytes()
        self.install("codex")
        self.assertEqual(path.read_bytes(), installed)
        self.assertEqual(len(list(path.parent.glob("*.before-codebase-memory-*"))), 1)

    def test_invalid_json_toml_and_existing_entries_are_never_rewritten(self):
        for cli, name, originals in (
            ("claude", ".claude.json", ['[]', '{"mcpServers":[]}', '{', '{"mcpServers":{"codebase-memory":{}}}']),
            ("codex", ".codex/config.toml", ['invalid = [', 'mcp_servers = { other = { command = "custom" } }']),
        ):
            path = self.home / name
            path.parent.mkdir(exist_ok=True)
            for original in originals:
                with self.subTest(cli=cli, original=original):
                    path.write_text(original)
                    self.install(cli, success=False)
                    self.assertEqual(path.read_text(), original)
                    self.assertEqual(list(path.parent.glob("*.before-codebase-memory-*")), [])

    def test_opencode_jsonc_and_nested_mcp_format_are_preserved(self):
        path = self.home / ".config/opencode/opencode.jsonc"
        path.parent.mkdir(parents=True)
        path.write_text("{// personal config\n}")
        self.install("opencode", success=False)
        self.assertFalse(path.with_suffix(".json").exists())
        path.unlink()
        path = path.with_suffix(".json")
        original = '{"mcp":{"servers":{"other":{"command":"custom"}}}}'
        path.write_text(original)
        self.install("opencode", success=False)
        self.assertEqual(path.read_text(), original)


if __name__ == "__main__":
    unittest.main()
