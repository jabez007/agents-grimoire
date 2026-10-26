#!/usr/bin/env python3
"""Exercise adding instruction files to OpenCode's config."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]
INSTALLER = PROJECT_ROOT / "opencode/install-instructions.py"


class OpenCodeInstructionsTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.config = self.root / "opencode.json"
        self.policy = self.root / "authority.md"
        self.policy.write_text("Authority rules\n")

    def install(self, success=True):
        result = subprocess.run(
            [sys.executable, str(INSTALLER), str(self.config), str(self.policy)],
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return result

    def test_create_config(self):
        self.install()
        config = json.loads(self.config.read_text())
        self.assertEqual(config["instructions"], [str(self.policy)])
        self.assertEqual(config["$schema"], "https://opencode.ai/config.json")
        self.assertEqual(list(self.root.glob("*.before-instructions-*")), [])

    def test_preserve_settings_backup_and_rerun(self):
        original = {
            "plugin": ["personal-plugin"],
            "instructions": ["CONTRIBUTING.md"],
        }
        original_bytes = json.dumps(original).encode()
        self.config.write_bytes(original_bytes)
        self.install()
        config = json.loads(self.config.read_text())
        self.assertEqual(config["plugin"], ["personal-plugin"])
        self.assertEqual(config["instructions"], ["CONTRIBUTING.md", str(self.policy)])
        backups = list(self.root.glob("opencode.json.before-instructions-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original_bytes)

        installed = self.config.read_bytes()
        result = self.install()
        self.assertIn("already configured", result.stdout)
        self.assertEqual(self.config.read_bytes(), installed)
        self.assertEqual(len(list(self.root.glob("*.before-instructions-*"))), 1)

    def test_update_symlink_target(self):
        target = self.root / "dotfiles-opencode.json"
        target.write_text("{}")
        self.config.symlink_to(target)
        self.install()
        self.assertTrue(self.config.is_symlink())
        self.assertEqual(json.loads(target.read_text())["instructions"], [str(self.policy)])

    def test_add_several_files_and_only_missing_ones(self):
        baseline = self.root / "baseline.md"
        baseline.write_text("Baseline rules\n")
        self.config.write_text(json.dumps({"instructions": [str(self.policy)]}))
        result = subprocess.run(
            [sys.executable, str(INSTALLER), str(self.config), str(baseline), str(self.policy)],
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        config = json.loads(self.config.read_text())
        self.assertEqual(config["instructions"], [str(baseline), str(self.policy)])
        self.assertIn(f"Added {baseline}", result.stdout)

    def test_reorder_setup_files_and_keep_user_entries(self):
        baseline = self.root / "baseline.md"
        baseline.write_text("Baseline rules\n")
        self.config.write_text(
            json.dumps({"instructions": ["CONTRIBUTING.md", str(self.policy), "notes.md", str(baseline)]})
        )
        command = [sys.executable, str(INSTALLER), str(self.config), str(baseline), str(self.policy)]
        result = subprocess.run(command, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Reordered", result.stdout)
        config = json.loads(self.config.read_text())
        self.assertEqual(
            config["instructions"],
            ["CONTRIBUTING.md", str(baseline), str(self.policy), "notes.md"],
        )

        installed = self.config.read_bytes()
        result = subprocess.run(command, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("already configured", result.stdout)
        self.assertEqual(self.config.read_bytes(), installed)

    def test_empty_config_is_treated_as_empty(self):
        for original in (b"", b"\n  \n"):
            with self.subTest(original=original):
                self.config.write_bytes(original)
                self.install()
                config = json.loads(self.config.read_text())
                self.assertEqual(config["instructions"], [str(self.policy)])

    def test_refuse_unparseable_or_jsonc_config(self):
        self.config.write_text("{ // comment\n}")
        result = self.install(success=False)
        self.assertIn("Cannot configure OpenCode instructions", result.stderr)
        self.assertEqual(self.config.read_text(), "{ // comment\n}")

        self.config.unlink()
        jsonc = self.root / "opencode.jsonc"
        jsonc.write_text("{}")
        self.install(success=False)
        self.assertFalse(self.config.exists())

    def test_refuse_non_list_instructions(self):
        self.config.write_text('{"instructions": "AGENTS.md"}')
        self.install(success=False)
        self.assertEqual(self.config.read_text(), '{"instructions": "AGENTS.md"}')


if __name__ == "__main__":
    unittest.main()
