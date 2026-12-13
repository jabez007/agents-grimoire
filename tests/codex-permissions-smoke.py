#!/usr/bin/env python3
"""Check Codex permission defaults through the updater and selected-client setup."""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import tomllib

PROJECT_ROOT = Path(__file__).resolve().parents[1]
UPDATER = PROJECT_ROOT / "codex/configure-permissions.py"
DEFAULTS = {
    "approval_policy": "on-request",
    "approvals_reviewer": "auto_review",
    "sandbox_mode": "workspace-write",
}


class CodexPermissionsTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.home = self.root / "home"
        self.home.mkdir()
        self.path = self.home / ".codex/config.toml"
        self.environment = dict(os.environ, HOME=str(self.home))
        for name in ("CODEX_HOME", "PI_CODING_AGENT_DIR", "PI_POLY_PROFILE", "CLAUDE_CONFIG_DIR"):
            self.environment.pop(name, None)

    def update(self, success=True):
        result = subprocess.run(
            [sys.executable, str(UPDATER)],
            env=self.environment,
            cwd=self.root,
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return result

    def write(self, text):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.path.write_text(text)

    def assert_defaults(self):
        self.assertTrue(self.path.is_file(), "setup did not create Codex config.toml")
        data = tomllib.loads(self.path.read_text())
        for key, value in DEFAULTS.items():
            self.assertEqual(data.get(key), value, key)
        return data

    def test_create_and_rerun(self):
        self.update()
        self.assertEqual(self.assert_defaults(), DEFAULTS)
        original = self.path.stat()
        self.update()
        self.assertEqual(self.path.stat().st_mtime_ns, original.st_mtime_ns)
        self.assertEqual(
            list(self.path.parent.glob("*.before-codex-permissions-*")), []
        )

    def test_replace_values_preserve_settings_and_backup(self):
        original = """# Personal settings
model = "personal-model"
approval_policy = "never"
"approvals_reviewer" = 'user'
'sandbox_mode' = "danger-full-access"

[mcp_servers.personal]
command = "my-server"
args = ["--keep"]

[features]
hooks = true
"""
        self.write(original)
        self.path.chmod(0o640)
        self.update()
        self.assertEqual(self.assert_defaults(), tomllib.loads(original) | DEFAULTS)
        self.assertIn("# Personal settings\n", self.path.read_text())
        self.assertIn(
            original[original.index("[mcp_servers.personal]") :], self.path.read_text()
        )
        backups = list(self.path.parent.glob("*.before-codex-permissions-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_text(), original)
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o640)
        installed = self.path.read_bytes()
        self.update()
        self.assertEqual(self.path.read_bytes(), installed)
        self.assertEqual(
            list(self.path.parent.glob("*.before-codex-permissions-*")), backups
        )

    def test_missing_keys_are_global_and_nested_names_are_preserved(self):
        original = """model = "personal-model"
[mcp_servers.personal.env]
approval_policy = "nested-value"
sandbox_mode = "nested-value"
approvals_reviewer = "nested-value"
"""
        self.write(original)
        self.update()
        self.assertEqual(self.assert_defaults(), tomllib.loads(original) | DEFAULTS)
        self.assertTrue(self.path.read_text().endswith(original))

    def test_multiline_values_and_lookalikes_in_strings(self):
        original = (
            'approval_policy = """\nnever"""\n'
            "notes = '''\nsandbox_mode = \"danger-full-access\"\n'''\n"
            'sandbox_mode = "read-only"\n'
        )
        self.write(original)
        self.update()
        self.assertEqual(self.assert_defaults(), tomllib.loads(original) | DEFAULTS)

    def test_already_configured_file_is_untouched(self):
        original = """# Keep my formatting
approval_policy = 'on-request'
approvals_reviewer = 'auto_review'
sandbox_mode = 'workspace-write'
"""
        self.write(original)
        self.update()
        self.assertEqual(self.path.read_text(), original)
        self.assertEqual(
            list(self.path.parent.glob("*.before-codex-permissions-*")), []
        )

    def test_invalid_or_unsupported_toml_is_untouched(self):
        for original in (
            "[broken",
            'approval_policy = "never"\napproval_policy = "on-request"',
            "[approval_policy]\nsandbox_approval = false\n",
        ):
            with self.subTest(original=original):
                self.write(original)
                self.update(success=False)
                self.assertEqual(self.path.read_text(), original)
                self.assertEqual(
                    list(self.path.parent.glob("*.before-codex-permissions-*")), []
                )

    def test_custom_home_and_symlink(self):
        profile = self.root / "custom codex"
        profile.mkdir()
        self.environment["CODEX_HOME"] = str(profile)
        self.path = profile / "config.toml"
        target = self.root / "dotfiles.toml"
        target.write_text('model = "personal-model"\n')
        self.path.symlink_to(target)
        self.update()
        self.assertTrue(self.path.is_symlink())
        self.assertEqual(self.assert_defaults()["model"], "personal-model")
        self.assertFalse((self.home / ".codex/config.toml").exists())
        self.assertEqual(
            len(list(self.root.glob("dotfiles.toml.before-codex-permissions-*"))), 1
        )

    def setup_cli(self, *arguments, python_available=True):
        bin_dir = self.root / "bin"
        bin_dir.mkdir(exist_ok=True)
        for name in ("codex", "claude"):
            if not (bin_dir / name).exists():
                (bin_dir / name).symlink_to("/bin/true")
        if not (bin_dir / "python3").exists():
            (bin_dir / "python3").symlink_to(
                sys.executable if python_available else "/bin/false"
            )
        environment = dict(self.environment, PATH=f"{bin_dir}:/usr/bin:/bin")
        return subprocess.run(
            [str(PROJECT_ROOT / "setup.sh"), *arguments, "none"],
            env=environment,
            cwd=self.root,
            capture_output=True,
            text=True,
            stdin=subprocess.DEVNULL,
            check=False,
        )

    def test_setup_updates_codex_without_flag(self):
        for original in (
            None,
            'approval_policy = "never"\nsandbox_mode = "read-only"\n',
        ):
            with self.subTest(original=original):
                if original is not None:
                    self.write(original)
                result = self.setup_cli("--only=codex")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assert_defaults()

    def test_setup_respects_selection(self):
        for arguments in (("--only=claude",), ("--skip=codex",)):
            with self.subTest(arguments=arguments):
                result = self.setup_cli(*arguments)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertFalse(self.path.exists())

    def test_setup_checks_python_before_writing(self):
        result = self.setup_cli("--only=codex", python_available=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Codex setup requires Python 3.11 or newer", result.stderr)
        self.assertEqual(list(self.home.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
