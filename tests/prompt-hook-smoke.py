#!/usr/bin/env python3
"""Exercise settings preservation and run the installed hook as a shell command."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]
INSTALLER = PROJECT_ROOT / "shared/install-prompt-hook.py"
MANAGED = "agents-grimoire-unslop"


class HookTestCase(unittest.TestCase):
    """Give each test a temporary settings path and a skill whose name holds shell metacharacters."""

    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.settings = self.root / "settings.json"
        # Shell metacharacters must stay literal in the installed command.
        self.skill = self.root / "skill ' $(touch INJECTED) `false`.md"
        self.skill.write_text("Complete unslop content\n")

    def install(self, success=True, extra=(), flags=()):
        """Run the installer on the test settings with the skill and any extra files."""
        result = subprocess.run(
            [
                sys.executable,
                str(INSTALLER),
                *flags,
                str(self.settings),
                str(self.skill),
                *map(str, extra),
            ],
            capture_output=True,
            text=True,
        )
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return result


class ClaudeHookTests(HookTestCase):

    def test_hook_prints_every_file_in_order(self):
        """The one managed hook prints the skill, then each reminder file after it."""
        reminder = self.root / "reminder ' $(touch INJECTED).md"
        reminder.write_text("Use the code graph\n")
        self.install(extra=[reminder])
        groups = json.loads(self.settings.read_text())["hooks"]["UserPromptSubmit"]
        self.assertEqual(len(groups), 1)
        result = subprocess.run(
            ["sh", "-c", groups[0]["hooks"][0]["command"]],
            cwd=self.root,
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(result.stdout, "Complete unslop content\nUse the code graph\n")
        self.assertFalse((self.root / "INJECTED").exists())

    def test_create_execute_and_reread(self):
        self.install()
        settings = json.loads(self.settings.read_text())
        hook = settings["hooks"]["UserPromptSubmit"][0]["hooks"][0]
        for content in [self.skill.read_text(), "Updated rules\n"]:
            self.skill.write_text(content)
            result = subprocess.run(
                ["sh", "-c", hook["command"]],
                cwd=self.root,
                input='{"prompt":"Draft a task"}',
                capture_output=True,
                text=True,
                check=True,
            )
            self.assertEqual(result.stdout, content)
            self.assertFalse((self.root / "INJECTED").exists())

    def test_preserve_settings_hooks_backup_and_rerun(self):
        personal = {"hooks": [{"type": "command", "command": "echo personal"}]}
        original = {
            "model": "personal-model",
            "enabledPlugins": {"personal": True},
            "hooks": {"UserPromptSubmit": [personal], "Stop": [personal]},
        }
        original_bytes = json.dumps(original).encode()
        self.settings.write_bytes(original_bytes)
        self.install()
        result = json.loads(self.settings.read_text())
        self.assertEqual(result["model"], original["model"])
        self.assertEqual(result["enabledPlugins"], original["enabledPlugins"])
        self.assertEqual(result["hooks"]["Stop"], [personal])
        self.assertEqual(result["hooks"]["UserPromptSubmit"][0], personal)
        backups = list(self.root.glob("settings.json.before-prompt-hook-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original_bytes)
        installed = self.settings.read_bytes()
        self.install()
        self.assertEqual(self.settings.read_bytes(), installed)
        self.assertEqual(list(self.root.glob("settings.json.before-prompt-hook-*")), backups)

    def test_upgrade_and_deduplicate_managed_hooks(self):
        old = {"type": "command", "command": "cat /old/skill # agents-grimoire: unslop"}
        personal = {"type": "command", "command": "echo keep"}
        self.settings.write_text(
            json.dumps(
                {
                    "hooks": {
                        "UserPromptSubmit": [
                            {"hooks": [old, personal]},
                            {"hooks": [old]},
                        ]
                    }
                }
            )
        )
        self.install()
        groups = json.loads(self.settings.read_text())["hooks"]["UserPromptSubmit"]
        self.assertEqual(len(groups), 2)
        self.assertEqual(groups[0], {"hooks": [personal]})
        self.assertEqual(len(groups[1]["hooks"]), 1)
        self.assertNotIn("/old/skill", groups[1]["hooks"][0]["command"])

    def test_empty_settings_are_treated_as_empty(self):
        for original in (b"", b"\n  \n"):
            with self.subTest(original=original):
                self.settings.write_bytes(original)
                self.install()
                installed = self.settings.read_bytes()
                self.assertEqual(len(json.loads(installed)["hooks"]["UserPromptSubmit"]), 1)
                self.install()
                self.assertEqual(self.settings.read_bytes(), installed)

    def test_invalid_settings_are_untouched(self):
        for value in [
            "{broken",
            "[]",
            '{"hooks": null}',
            '{"hooks":{"UserPromptSubmit":[{}]}}',
            # A broken entry for another event means the file is not ours to fix.
            '{"hooks":{"Stop":"invalid"}}',
            '{"hooks":{"Stop":[{"hooks":["echo"]}]}}',
        ]:
            with self.subTest(value=value):
                self.settings.write_text(value)
                self.install(success=False)
                self.assertEqual(self.settings.read_text(), value)
                self.assertEqual(list(self.root.glob("*.before-prompt-hook-*")), [])

    def test_preserve_settings_symlink(self):
        target = self.root / "personal.json"
        target.write_text('{"theme":"dark"}')
        self.settings.symlink_to(target)
        self.install()
        self.assertTrue(self.settings.is_symlink())
        self.assertEqual(json.loads(target.read_text())["theme"], "dark")


class AntigravityHookTests(HookTestCase):
    """Antigravity's hooks.json names each hook and runs PreInvocation before every model call."""

    def install_antigravity(self, success=True, extra=()):
        return self.install(success, extra, flags=["--antigravity"])

    def run_hook(self, event):
        handlers = json.loads(self.settings.read_text())[MANAGED]["PreInvocation"]
        self.assertEqual(len(handlers), 1)
        result = subprocess.run(
            ["sh", "-c", handlers[0]["command"]],
            cwd=self.root,
            input=json.dumps(event),
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertFalse((self.root / "INJECTED").exists())
        return json.loads(result.stdout)

    def test_injects_files_once_per_turn(self):
        reminder = self.root / "reminder ' $(touch INJECTED).md"
        reminder.write_text("Use the code graph\n")
        self.install_antigravity(extra=[reminder])
        message = {"systemMessage": "Complete unslop content\nUse the code graph\n"}
        # Protojson leaves out a zero invocationNum, so its absence is the first call.
        for event in ({}, {"invocationNum": 0, "hookEventName": "PreInvocation"}):
            self.assertEqual(self.run_hook(event), {"injectSteps": [{"systemMessage": message}]})
        self.assertEqual(self.run_hook({"invocationNum": 3}), {})
        self.skill.write_text("Updated rules\n")
        self.assertIn("Updated rules", json.dumps(self.run_hook({})))

    def test_keeps_other_named_hooks_and_reruns_cleanly(self):
        personal = {"PreInvocation": [{"type": "command", "command": "./mine.sh"}]}
        stale = {"PreInvocation": [{"command": "cat /old/skill"}], "enabled": False}
        self.settings.write_text(json.dumps({"personal": personal, MANAGED: stale}))
        self.install_antigravity()
        config = json.loads(self.settings.read_text())
        self.assertEqual(config["personal"], personal)
        self.assertEqual(list(config[MANAGED]), ["PreInvocation"])
        self.assertEqual(config[MANAGED]["PreInvocation"][0]["timeout"], 5)
        installed = self.settings.read_bytes()
        self.install_antigravity()
        self.assertEqual(self.settings.read_bytes(), installed)
        self.assertEqual(len(list(self.root.glob("settings.json.before-prompt-hook-*"))), 1)

    def test_invalid_antigravity_config_is_untouched(self):
        for value in ["{broken", "[]"]:
            with self.subTest(value=value):
                self.settings.write_text(value)
                self.install_antigravity(success=False)
                self.assertEqual(self.settings.read_text(), value)


if __name__ == "__main__":
    unittest.main()
