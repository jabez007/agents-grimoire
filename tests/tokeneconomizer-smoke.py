"""Exercise the TokenEconomizer installer with local sources and fake native CLIs."""

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INSTALLER = ROOT / "plugins/install-tokeneconomizer.py"
SPEC = importlib.util.spec_from_file_location("install_tokeneconomizer", INSTALLER)
TE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(TE)

# These fixtures implement the native CLI interface, including persisted enablement.
# No fixture starts an agent, a model request, or a real network operation.
CLIENT = r"""
import json, os, pathlib, sys
client = pathlib.Path(sys.argv[0]).name
args = sys.argv[1:]
with open(os.environ['CALL_LOG'], 'a') as stream:
    stream.write(json.dumps([client, *args]) + '\n')
home = pathlib.Path(os.environ['HOME'])
profile = pathlib.Path(os.environ.get('CODEX_HOME' if client == 'codex' else 'CLAUDE_CONFIG_DIR') or home / ('.'+client))
state_path = profile / 'native-state.json'
state = json.loads(state_path.read_text()) if state_path.exists() else {}
if args == ['--version']:
    print(os.environ.get('CLIENT_VERSION') or ('0.164.0' if client == 'codex' else '2.1.310'))
    sys.exit()
if '--help' in args:
    print('--json')
    sys.exit()
if args[:1] != ['plugin']:
    sys.exit()
if args[1:3] == ['marketplace', 'list']:
    rows = []
    if 'marketplace' in state:
        rows = [{'name': 'tokeneconomizer', 'root' if client == 'codex' else 'path': state['marketplace']}]
    print(json.dumps({'marketplaces': rows} if client == 'codex' else rows))
    sys.exit()
if args[1:2] == ['list']:
    rows = [state['plugin']] if 'plugin' in state else []
    print(json.dumps({'installed': rows} if client == 'codex' else rows))
    sys.exit()
if os.environ.get('FAIL_REGISTER') == client:
    sys.exit(7)
if args[1:3] == ['marketplace', 'add']:
    state['marketplace'] = args[3]
elif args[1] in ('add', 'install', 'update'):
    state['plugin'] = {'pluginId' if client == 'codex' else 'id': 'tokeneconomizer@tokeneconomizer',
                       'enabled': True, 'version': os.environ.get('PLUGIN_VERSION', '0.1.0'), 'scope': 'user'}
else:
    sys.exit(8)
profile.mkdir(parents=True, exist_ok=True)
state_path.write_text(json.dumps(state))
"""

GIT = r"""
import json, os, pathlib, shutil, sys
args = sys.argv[1:]
with open(os.environ['CALL_LOG'], 'a') as stream:
    stream.write(json.dumps(['git', *args]) + '\n')
if args[0] == 'init':
    pathlib.Path(args[-1]).mkdir()
    sys.exit()
target, action = pathlib.Path(args[1]), args[2]
if action == 'fetch':
    if os.environ.get('FAIL_FETCH'): sys.exit(9)
    shutil.copytree(os.environ['SOURCE_FIXTURE'], target, dirs_exist_ok=True)
elif action == 'rev-parse':
    print(os.environ['FETCH_REVISION'])
elif action != 'checkout':
    sys.exit(10)
"""

BUILDER = r"""
import json, os, pathlib, sys
if os.environ.get('FAIL_BUILD'): sys.exit(11)
out = pathlib.Path(sys.argv[sys.argv.index('--out') + 1])
plugin = out / 'tokeneconomizer'
for client in ('claude', 'codex'):
    path = plugin / ('.'+client+'-plugin/plugin.json')
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps({'name': 'tokeneconomizer', 'version': '0.1.0'}))
path = out / '.claude-plugin/marketplace.json'
path.parent.mkdir()
path.write_text(json.dumps({'name': 'tokeneconomizer', 'plugins': [{'name': 'tokeneconomizer', 'source': './tokeneconomizer'}]}))
path = plugin / 'lib/tokeneconomizer/plugin/cli.py'
path.parent.mkdir(parents=True)
path.write_text('# fixture runtime\n')
scripts = plugin / 'scripts'
scripts.mkdir()
(scripts / 'te_bootstrap.py').write_text('import os, sys\nif os.environ.get("FAIL_RUNTIME"): sys.exit(12)\nprint(\'{"toolprune":{"toolprune":"auto"}}\')\n')
(scripts / 'te').write_text('#!/bin/sh\nexit 0\n')
(scripts / 'te').chmod(0o755)
"""


class Fixture(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="grimoire-tokeneconomizer-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.home, self.bin = self.root / "home space", self.root / "bin"
        self.home.mkdir()
        self.bin.mkdir()
        source = self.root / "source"
        (source / "scripts").mkdir(parents=True)
        (source / "scripts/build_plugin.py").write_text(BUILDER)
        (source / "LICENSE").write_text("fixture Apache-2.0 license\n")
        (source / "NOTICE").write_text("fixture attribution\n")
        self.env = dict(
            os.environ,
            HOME=str(self.home),
            PATH=f"{self.bin}:/usr/bin:/bin",
            SOURCE_FIXTURE=str(source),
            CALL_LOG=str(self.root / "calls"),
            FETCH_REVISION=TE.REVISION,
        )
        for key in (
            "CODEX_HOME",
            "CLAUDE_CONFIG_DIR",
            "PI_CODING_AGENT_DIR",
            "PI_POLY_PROFILE",
            "TOKENECONOMIZER_HOME",
        ):
            self.env.pop(key, None)
        self.bundle = (
            self.home / ".local/share/agents-grimoire/tokeneconomizer/marketplace"
        )
        self.settings = self.home / ".tokeneconomizer/config.json"
        (self.bin / "python3").symlink_to(sys.executable)
        self.stub("git", GIT)
        self.stub("codex", CLIENT)
        self.stub("opencode", "")

    def stub(self, name, script):
        target = self.bin / name
        target.write_text(f"#!{sys.executable}\n" + script)
        target.chmod(0o755)

    def command(self, args, success=True):
        result = subprocess.run(
            args,
            env=self.env,
            cwd=self.root,
            input="",
            text=True,
            capture_output=True,
            timeout=60,
            check=False,
        )
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def helper(self, *args, success=True):
        return self.command([sys.executable, str(INSTALLER), *args], success)

    def setup(self, *args, success=True):
        return self.command([str(ROOT / "setup.sh"), *args], success)

    def calls(self):
        path = self.root / "calls"
        return (
            [json.loads(line) for line in path.read_text().splitlines()]
            if path.exists()
            else []
        )

    def native_state(self, client="codex", **updates):
        key = "CODEX_HOME" if client == "codex" else "CLAUDE_CONFIG_DIR"
        profile = Path(self.env.get(key) or self.home / f".{client}")
        path = profile / "native-state.json"
        data = json.loads(path.read_text()) if path.exists() else {}
        if updates:
            profile.mkdir(parents=True, exist_ok=True)
            data.update(updates)
            path.write_text(json.dumps(data))
        return data


class InstallTests(Fixture):
    def test_pinned_install_is_self_contained_and_repeat_does_not_fetch(self):
        self.helper("--install")
        fetch = [call for call in self.calls() if "fetch" in call]
        self.assertEqual(len(fetch), 1)
        self.assertEqual(fetch[0][-4:], ["--depth", "1", TE.SOURCE, TE.REVISION])
        self.assertEqual(
            (self.bundle / "tokeneconomizer/LICENSE").read_text(),
            "fixture Apache-2.0 license\n",
        )
        self.assertTrue((self.bundle / "tokeneconomizer/NOTICE").is_file())
        self.assertFalse(self.settings.exists())
        self.helper("--check")
        self.helper("--install")
        self.assertEqual(len([call for call in self.calls() if "fetch" in call]), 1)
        self.assertEqual(list(self.bundle.parent.iterdir()), [self.bundle])

    def test_failed_download_build_or_runtime_never_publishes_bundle(self):
        for key in ("FAIL_FETCH", "FAIL_BUILD", "FAIL_RUNTIME"):
            with self.subTest(key=key):
                self.env[key] = "1"
                self.helper("--install", success=False)
                del self.env[key]
                self.assertFalse(self.bundle.exists())
                self.assertEqual(list(self.bundle.parent.iterdir()), [])

    def test_wrong_revision_is_rejected_before_build(self):
        self.env["FETCH_REVISION"] = "0" * 40
        result = self.helper("--install", success=False)
        self.assertIn("does not match the pinned commit", result.stderr)
        self.assertFalse(self.bundle.exists())

    def test_unmanaged_directory_and_symlink_are_preserved(self):
        self.bundle.mkdir(parents=True)
        personal = self.bundle / "personal"
        personal.write_text("keep")
        self.helper("--install", success=False)
        self.assertEqual(personal.read_text(), "keep")
        personal.unlink()
        self.bundle.rmdir()
        self.bundle.symlink_to(self.root / "source")
        self.helper("--install", success=False)
        self.assertTrue(self.bundle.is_symlink())
        self.assertEqual(self.calls(), [])

    def test_failed_update_preserves_previous_managed_bundle(self):
        self.helper("--install")
        receipt = self.bundle / TE.RECEIPT
        receipt.write_text(json.dumps({"revision": "1" * 40, "version": "0.0.1"}))
        self.env["FAIL_RUNTIME"] = "1"
        self.helper("--install", success=False)
        self.assertEqual(json.loads(receipt.read_text())["revision"], "1" * 40)
        del self.env["FAIL_RUNTIME"]
        self.helper("--install")
        self.assertEqual(json.loads(receipt.read_text())["revision"], TE.REVISION)


class RegistrationTests(Fixture):
    def setUp(self):
        super().setUp()
        self.helper("--install")
        self.stub("claude", CLIENT)

    def test_native_registration_preserves_hooks_and_repeat_keeps_settings(self):
        for client, filename in (("codex", "hooks.json"), ("claude", "settings.json")):
            with self.subTest(client=client):
                profile = self.home / f".{client}"
                profile.mkdir(exist_ok=True)
                hooks = profile / filename
                original = '{"hooks":{"Stop":[{"hooks":[{"command":"mempalace"}]}],"UserPromptSubmit":[{"hooks":[{"command":"unslop"}]}]}}\n'
                hooks.write_text(original)
                self.helper("--register", client)
                self.assertEqual(hooks.read_text(), original)
                self.assertTrue(self.native_state(client)["plugin"]["enabled"])
                self.assertEqual(
                    self.native_state(client)["marketplace"], str(self.bundle)
                )
        self.assertEqual(json.loads(self.settings.read_text()), TE.DEFAULTS)
        self.assertEqual(self.settings.stat().st_mode & 0o777, 0o600)
        custom = '{"toolprune":"off", "microskills":"envfacts", "custom":42}\n'
        self.settings.write_text(custom)
        for client in ("codex", "claude"):
            self.helper("--register", client)
        self.assertEqual(self.settings.read_text(), custom)
        self.assertEqual(
            len(
                [
                    call
                    for call in self.calls()
                    if call[1:4] == ["plugin", "marketplace", "add"]
                ]
            ),
            2,
        )

    def test_custom_profiles_and_state_directory_are_honored(self):
        self.env.update(
            CODEX_HOME=str(self.root / "codex-profile"),
            CLAUDE_CONFIG_DIR=str(self.root / "claude-profile"),
            TOKENECONOMIZER_HOME=str(self.root / "learning"),
        )
        for client in ("codex", "claude"):
            self.helper("--register", client)
            self.assertIn("plugin", self.native_state(client))
            self.assertFalse((self.home / f".{client}").exists())
        self.assertTrue((self.root / "learning/config.json").exists())
        self.assertFalse(self.settings.exists())

    def test_disabled_plugin_is_not_enabled_or_reinstalled(self):
        for client in ("codex", "claude"):
            self.helper("--register", client)
            state = self.native_state(client)
            state["plugin"]["enabled"] = False
            self.native_state(client, **state)
            before = len(self.calls())
            result = self.helper("--register", client)
            self.assertIn("disabled; preserved", result.stdout)
            self.assertFalse(self.native_state(client)["plugin"]["enabled"])
            self.assertTrue(all("list" in call for call in self.calls()[before:]))

    def test_foreign_marketplace_is_not_replaced(self):
        for client in ("codex", "claude"):
            self.native_state(client, marketplace="/personal/plugin")
            result = self.helper("--register", client, success=False)
            self.assertIn("another source; preserved", result.stderr)
            self.assertEqual(
                self.native_state(client)["marketplace"], "/personal/plugin"
            )
        self.assertFalse(self.settings.exists())

    def test_invalid_settings_are_preserved_before_registration(self):
        self.settings.parent.mkdir()
        for content in ("not json", "[]"):
            self.settings.write_text(content)
            self.helper("--register", "codex", success=False)
            self.assertEqual(self.settings.read_text(), content)
            self.assertEqual(self.native_state(), {})

    def test_failed_registration_and_wrong_version_report_failure(self):
        self.env["FAIL_REGISTER"] = "codex"
        self.helper("--register", "codex", success=False)
        self.env.pop("FAIL_REGISTER")
        self.env["PLUGIN_VERSION"] = "0.0.1"
        result = self.helper("--register", "codex", success=False)
        self.assertIn("did not produce an enabled", result.stderr)


class SetupTests(Fixture):
    def test_ordinary_setup_does_not_install_or_register(self):
        self.setup("--only=opencode", "none")
        self.assertFalse(self.bundle.exists())
        self.assertFalse(self.settings.exists())
        self.assertEqual(self.calls(), [])

    def test_install_only_does_not_create_settings_or_register_clients(self):
        self.setup("--only=opencode", "--install-tokeneconomizer", "none")
        self.assertTrue(self.bundle.exists())
        self.assertFalse(self.settings.exists())
        self.assertFalse(any("plugin" in call for call in self.calls()))

    def test_selection_and_repeat_registration_without_install(self):
        self.stub("claude", CLIENT)
        self.setup(
            "--only=codex",
            "--install-tokeneconomizer",
            "--with-tokeneconomizer",
            "none",
        )
        self.assertIn("plugin", self.native_state())
        self.assertEqual(self.native_state("claude"), {})
        count = len([call for call in self.calls() if "fetch" in call])
        self.setup("--skip=claude,opencode", "--with-tokeneconomizer", "none")
        self.assertEqual(len([call for call in self.calls() if "fetch" in call]), count)
        self.assertFalse(any(call[0] == "claude" for call in self.calls()))

    def test_unsupported_clients_are_reported_without_registration(self):
        for cli in ("agy", "pi"):
            self.stub(cli, "")
        self.helper("--install")
        result = self.setup("--skip=codex", "--with-tokeneconomizer", "none")
        for cli in ("antigravity", "opencode", "pi"):
            self.assertIn(
                f"{cli}: TokenEconomizer registration is not supported", result.stdout
            )
        self.assertFalse(self.settings.exists())

    def test_missing_bundle_and_old_client_fail_before_setup_writes(self):
        self.setup("--only=codex", "--with-tokeneconomizer", "none", success=False)
        self.assertEqual(list(self.home.iterdir()), [])
        self.env["CLIENT_VERSION"] = "0.140.0"
        result = self.setup(
            "--only=codex",
            "--install-tokeneconomizer",
            "--with-tokeneconomizer",
            "none",
            success=False,
        )
        self.assertIn("requires codex >=", result.stderr)
        self.assertEqual(list(self.home.iterdir()), [])
        self.assertFalse(any(call[0] == "git" for call in self.calls()))

    def test_explicit_install_failure_is_not_reported_as_success(self):
        self.env["FAIL_FETCH"] = "1"
        result = self.setup(
            "--only=codex", "--install-tokeneconomizer", "none", success=False
        )
        self.assertIn("TokenEconomizer setup failed", result.stderr)
        self.assertFalse((self.home / ".codex/AGENTS.md").exists())


if __name__ == "__main__":
    unittest.main()
