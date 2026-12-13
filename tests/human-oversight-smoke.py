"""Exercise oversight setup with a fake Git remote and disposable client profiles."""

import importlib.util
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INSTALLER = ROOT / "plugins/install-human-oversight.py"
SPEC = importlib.util.spec_from_file_location("install_human_oversight", INSTALLER)
OVERSIGHT = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(OVERSIGHT)

ARCHIFY_SOURCE = """\
---
name: archify
description: {description}
license: Apache-2.0
metadata:
  version: "3.3"
  author: tt-a1i
---

# Archify

Run commands from your working directory. Use a folder `.archify/<type>-<slug>-<YYYYMMDD-HHMMSS>/` there (local time, chosen once).

Read [the evidence guide](references/repository-authoring.md).
"""

ARCHIFY_INSTALLED = """\
---
name: archify
description: "Create interactive diagrams and explainers, or inspect repository architecture. Use only when the user requests one of these outcomes."
license: Apache-2.0
metadata:
  version: "3.3"
  author: tt-a1i
---

# Archify

Agents-Grimoire adjusts this skill's invocation and output defaults.

[archify explainer: on-demand]

Run Archify when the user requests its output.

Run generation commands from the artifact directory. Pass the reviewed worktree root to commands that verify source evidence. Use a private directory outside the checkout (`mktemp -d`).

Read [the evidence guide](references/repository-authoring.md).
"""

STUB = r"""
import json
import os
from pathlib import Path
import shutil
import sys

command = Path(sys.argv[0]).name
args = sys.argv[1:]
with open(os.environ["CALL_LOG"], "a") as log:
    log.write(json.dumps([command, *args]) + "\n")
if command == "git":
    if args[0] == "init":
        Path(args[-1]).mkdir()
        sys.exit()
    checkout, action = Path(args[1]), args[4]
    if action == "fetch":
        if os.environ.get("FAIL_FETCH"):
            sys.exit(9)
        repository = args[-2].rsplit("/", 1)[1].removesuffix(".git")
        (checkout / "fixture").write_text(repository + "\n" + args[-1])
    else:
        repository, sha = (checkout / "fixture").read_text().splitlines()
        if action == "rev-parse":
            print(os.environ.get("WRONG_PIN") or sha)
        elif action == "checkout":
            shutil.copytree(Path(os.environ["SOURCES"]) / repository, checkout, dirs_exist_ok=True)
        else:
            sys.exit(10)
    sys.exit()

profile = Path(os.environ["HOME"]) / (command + "-state.json")
state = json.loads(profile.read_text()) if profile.exists() else {}
if args[:3] == ["plugin", "marketplace", "list"]:
    key = "root" if command == "codex" else "path"
    rows = [{"name": "floorplan", key: state["marketplace"]}] if "marketplace" in state else []
    print(json.dumps({"marketplaces": rows} if command == "codex" else rows))
    sys.exit()
if args[:2] == ["plugin", "list"]:
    rows = [state["plugin"]] if "plugin" in state else []
    print(json.dumps({"installed": rows} if command == "codex" else rows))
    sys.exit()
if args[:3] == ["plugin", "marketplace", "add"]:
    state["marketplace"] = args[3]
elif args[:3] == ["plugin", "marketplace", "remove"]:
    del state["marketplace"]
elif args[0] == "plugin" and args[1] in ("install", "update", "add"):
    key = "pluginId" if command == "codex" else "id"
    state["plugin"] = {key: args[2], "version": "0.11.0", "enabled": True, "scope": "user"}
elif args[0] == "plugin" and args[1] in ("uninstall", "remove"):
    del state["plugin"]
else:
    sys.exit(11)
profile.write_text(json.dumps(state))
"""


class Setup(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="grimoire-human-oversight-")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.home, self.bin = self.root / "home space", self.root / "bin"
        self.home.mkdir()
        self.bin.mkdir()
        self.cache = self.home / ".local/share/agents-grimoire/oversight"
        self.log = self.root / "calls.jsonl"
        self.sources = self.root / "sources"
        self.env = {
            "HOME": str(self.home),
            "PATH": str(self.bin),
            "CALL_LOG": str(self.log),
            "SOURCES": str(self.sources),
            "CLAUDE_CONFIG_DIR": str(self.home / "custom claude"),
            "CODEX_HOME": str(self.home / "custom codex"),
            "PI_CODING_AGENT_DIR": str(self.home / "custom pi"),
        }
        programs = ("git", "claude", "codex", "opencode", "pi", "agy")
        for program in programs:
            path = self.bin / program
            path.write_text(f"#!{sys.executable}\n" + STUB, encoding="utf-8")
            path.chmod(0o755)
        (self.bin / "python3").symlink_to(sys.executable)
        (self.bin / "dirname").symlink_to("/usr/bin/dirname")
        for tool in OVERSIGHT.TOOLS.values():
            source = self.sources / tool.repo.rsplit("/", 1)[1]
            (source / (tool.source_skill or tool.skill)).mkdir(parents=True)
            skill = source / (tool.source_skill or tool.skill) / "SKILL.md"
            if tool.skill == "archify":
                skill.write_text(ARCHIFY_SOURCE.format(description='"Example skill"'))
            else:
                skill.write_text("# Upstream")
            for file in (*tool.required, *tool.files):
                asset = source / file
                if not asset.exists():
                    asset.parent.mkdir(parents=True, exist_ok=True)
                    asset.write_text("fixture")

    def setup(self, *args, **kwargs):
        return self.run_setup("oversight", *args, **kwargs)

    def run_setup(self, *args, expected=0, **env):
        result = subprocess.run(
            ["/bin/bash", str(ROOT / "setup.sh"), *args],
            env=self.env | env,
            text=True,
            capture_output=True,
            stdin=subprocess.DEVNULL,
            timeout=30,
        )
        self.assertEqual(result.returncode, expected, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()]

    def test_group_install_rerun_and_selected_remove(self):
        config = Path(self.env["CODEX_HOME"]) / "config.toml"
        config.parent.mkdir()
        config.write_text('model = "personal"\n')
        result = self.run_setup(
            "--only=claude,codex,pi", "--install-human-oversight-tools", "none"
        )
        self.assertIn("pi: floorplan registration is unsupported", result)
        self.assertIn("Hunk review requires", result)
        self.assertIn("Node.js 18", result)
        # Codex and Pi share ~/.agents/skills; Claude Code has its own folder.
        links = (
            self.home / ".agents/skills/hunk-review",
            self.home / "custom claude/skills/hunk-review",
            self.home / ".agents/skills/archify",
        )
        for link in links:
            self.assertTrue(link.is_symlink())
        for link in links[:2]:
            self.assertEqual((link / "SKILL.md").read_text(), "# Upstream")
        archify = (links[2] / "SKILL.md").read_text()
        self.assertIn("[archify explainer: on-demand]", archify)
        self.assertIn("private directory outside the checkout", archify)
        self.assertIn("Use only when the user requests", archify)
        self.assertNotIn(".archify/<type>", archify)
        self.assertFalse((self.home / ".config/opencode").exists())
        self.assertFalse((self.home / "custom pi/skills").exists())
        self.assertFalse((self.home / "custom claude/settings.json").exists())
        self.assertFalse((self.home / ".gitconfig").exists())
        self.assertEqual(config.read_text(), 'model = "personal"\n')
        call_count = len(self.calls())
        self.run_setup(
            "--install-human-oversight-tools", "--skip", "opencode,agy"
        )
        self.assertFalse(
            any(
                row[0] == "git" or "add" in row or "install" in row
                for row in self.calls()[call_count:]
            )
        )
        self.setup("remove", "all", "--only=codex,pi")
        self.setup("remove", "all", "--only=codex,pi")
        self.assertFalse(links[0].is_symlink())
        self.assertFalse(links[2].is_symlink())
        self.assertTrue(links[1].is_symlink())
        self.assertTrue((self.cache / "floorplan/LICENSE").is_file())
        self.assertEqual(json.loads((self.home / "codex-state.json").read_text()), {})
        self.assertEqual(config.read_text(), 'model = "personal"\n')

    def test_personal_skill_and_external_marketplace(self):
        dest = self.home / ".agents/skills"
        dest.mkdir(parents=True)
        (dest / "archify").symlink_to(self.root / "missing user skill")
        (dest / "hunk-review").mkdir()
        for action in ("install", "remove"):
            output = self.setup(action, "archify,hunk", "--only=opencode")
            self.assertEqual(output.count("preserved existing"), 2)
            self.assertTrue((dest / "archify").is_symlink())
            self.assertTrue((dest / "hunk-review").is_dir())
        state = self.home / "claude-state.json"
        state.write_text(json.dumps({"marketplace": "/other/floorplan"}))
        for action in ("install", "remove"):
            output = self.setup(action, "floorplan", "--only=claude", expected=1)
            self.assertIn("has another source", output)
            self.assertEqual(
                json.loads(state.read_text()), {"marketplace": "/other/floorplan"}
            )

    def test_antigravity_reads_the_shared_folder(self):
        output = self.setup("install", "hunk", "--only=agy")
        self.assertNotIn("unsupported", output)
        link = self.home / ".agents/skills/hunk-review"
        self.assertEqual(link.readlink(), self.cache / "hunk/hunk-review")
        self.setup("remove", "hunk", "--only=agy")
        self.assertFalse(link.is_symlink())

    def test_antigravity_before_the_shared_folder_is_skipped(self):
        (self.bin / "agy").write_text("#!/bin/sh\necho 1.2.14\n")
        output = self.setup("install", "hunk", "--only=agy", expected=2)
        self.assertIn(
            "antigravity: hunk needs agy 1.5.16 or newer and was skipped.", output
        )
        self.assertFalse((self.home / ".agents").exists())
        self.assertFalse(self.cache.exists())
        output = self.setup("install", "hunk", "--only=agy,codex")
        self.assertIn("antigravity: hunk needs agy 1.5.16 or newer", output)
        self.assertTrue((self.home / ".agents/skills/hunk-review").is_symlink())
        self.setup("remove", "hunk", "--only=agy")
        self.assertFalse((self.home / ".agents/skills/hunk-review").is_symlink())

    def test_poly_profile_without_a_command_reads_the_shared_folder(self):
        (self.home / ".poly/agent").mkdir(parents=True)
        output = self.setup("install", "hunk", "--only=poly")
        self.assertNotIn("unsupported", output)
        link = self.home / ".agents/skills/hunk-review"
        self.assertEqual(link.readlink(), self.cache / "hunk/hunk-review")
        self.setup("remove", "hunk", "--only=poly")
        self.assertFalse(link.is_symlink())

    def test_old_opencode_and_pi_links_move_to_the_shared_folder(self):
        old_links = {
            self.home / ".config/opencode/skills/hunk-review": self.cache / "hunk/hunk-review",
            self.home / "custom pi/skills/archify": self.cache / "archify/archify",
        }
        personal = self.home / ".config/opencode/skills/archify"
        for link, target in old_links.items():
            link.parent.mkdir(parents=True, exist_ok=True)
            link.symlink_to(target, target_is_directory=True)
        personal.symlink_to(self.root / "personal archify", target_is_directory=True)
        output = self.setup("install", "hunk,archify", "--only=opencode,pi")
        for link, target in old_links.items():
            self.assertFalse(link.is_symlink(), link)
            self.assertIn(f"removed old link {link}", output)
            shared = self.home / ".agents/skills" / link.name
            self.assertEqual(shared.readlink(), target)
        self.assertEqual(personal.readlink(), self.root / "personal archify")

    def test_old_link_stays_when_the_shared_entry_is_not_setups(self):
        old = self.home / ".config/opencode/skills/hunk-review"
        old.parent.mkdir(parents=True)
        old.symlink_to(self.cache / "hunk/hunk-review", target_is_directory=True)
        shared = self.home / ".agents/skills/hunk-review"
        shared.parent.mkdir(parents=True)
        shared.write_text("mine\n")
        output = self.setup("install", "hunk", "--only=opencode")
        self.assertIn(f"preserved existing {shared}", output)
        self.assertEqual(shared.read_text(), "mine\n")
        self.assertEqual(old.readlink(), self.cache / "hunk/hunk-review")

    def test_pi_folder_that_is_the_shared_folder_keeps_its_link(self):
        self.env["PI_CODING_AGENT_DIR"] = str(self.home / ".agents")
        # The second run finds its own link in the old Pi folder.
        self.setup("install", "hunk", "--only=pi")
        self.setup("install", "hunk", "--only=pi")
        shared = self.home / ".agents/skills/hunk-review"
        self.assertEqual(shared.readlink(), self.cache / "hunk/hunk-review")

    def test_refuse_unknown_or_unsupported_before_writes(self):
        self.setup("install", "review-guide", expected=2)
        self.setup("install", "floorplan", "--only=pi", expected=2)
        self.setup("install", "hunk", "--only=claude", "--skip=pi", expected=1)
        self.setup("install", "hunk", "none", expected=2)
        self.assertFalse(self.cache.exists())
        self.assertFalse(self.log.exists())

    def test_group_flag_rejects_ordinary_setup_arguments_before_writes(self):
        flag = "--install-human-oversight-tools"
        for args in (
            ("--install-review-tools", flag),
            (flag, "--with-serena"),
            (flag, "faolan"),
        ):
            output = self.run_setup(*args, expected=2)
            self.assertIn("Run ordinary setup separately", output)
        self.run_setup(flag, "--only=claude", "--skip=pi", expected=1)
        self.assertFalse(self.cache.exists())
        self.assertFalse(self.log.exists())

    def test_fetch_pin_failure_upgrade_and_missing_git(self):
        output = self.setup("fetch", "archify", WRONG_PIN="mismatch", expected=1)
        self.assertIn("revision does not match", output)
        path = self.cache / "archify"
        self.assertFalse(path.exists())
        self.setup("fetch", "archify")
        marker = path / OVERSIGHT.RECEIPT
        receipt = json.loads(marker.read_text())
        old = receipt | {"revision": "0" * 40}
        marker.write_text(json.dumps(old))
        self.setup("fetch", "archify", FAIL_FETCH="1", expected=1)
        self.assertEqual(json.loads(marker.read_text()), old)
        self.setup("fetch", "archify")
        self.assertEqual(json.loads(marker.read_text()), receipt)
        (self.bin / "git").unlink()
        self.setup("fetch", "archify")
        self.assertIn("Git is required", self.setup("fetch", "hunk", expected=1))

    def test_fetch_never_registers_clients(self):
        configs = {
            Path(self.env["CODEX_HOME"]) / "config.toml": 'model = "personal"\n',
            Path(self.env["CLAUDE_CONFIG_DIR"])
            / "settings.json": '{"theme": "dark"}\n',
            self.home / ".config/opencode/opencode.json": '{"theme": "dark"}\n',
        }
        for path, contents in configs.items():
            path.parent.mkdir(parents=True)
            path.write_text(contents)
        before = sorted(self.home.rglob("*"))
        result = subprocess.run(
            [
                sys.executable,
                str(INSTALLER),
                "fetch",
                "all",
                "--client",
                "codex",
                "--client",
                "claude",
            ],
            env=self.env,
            text=True,
            capture_output=True,
            timeout=30,
        )
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("fetch does not accept --client", result.stderr)
        self.assertFalse(self.log.exists())
        self.assertEqual(sorted(self.home.rglob("*")), before)

        self.setup("fetch", "all")
        self.assertEqual({row[0] for row in self.calls()}, {"git"})
        self.assertEqual(
            sorted(
                path
                for path in self.home.rglob("*")
                if not path.is_relative_to(self.home / ".local")
            ),
            before,
        )
        for path, contents in configs.items():
            self.assertEqual(path.read_text(), contents)

    def test_archify_transforms_single_and_multiline_descriptions(self):
        skill = self.root / "SKILL.md"
        descriptions = (
            '"Create interactive diagrams as standalone HTML."',
            '"Create interactive diagrams as standalone HTML.\n'
            '  Inspect \\"source evidence\\" for code-backed diagrams.\n'
            '  Use a one-page explainer for a process or design."',
        )
        for description in descriptions:
            with self.subTest(description=description):
                skill.write_text(ARCHIFY_SOURCE.format(description=description))
                OVERSIGHT.configure_archify(skill)
                self.assertEqual(skill.read_text(), ARCHIFY_INSTALLED)

    def test_skip_and_cleanup_after_harness_removal(self):
        self.setup("install", "hunk", "--skip=claude,codex,pi")
        link = self.home / ".agents/skills/hunk-review"
        self.assertTrue(link.is_symlink())
        (self.bin / "opencode").unlink()
        self.setup("remove", "hunk", "--only=opencode")
        self.assertFalse(link.is_symlink())

    def test_native_upgrade_and_disabled_plugin_preservation(self):
        self.setup("install", "floorplan", "--only=claude,codex")
        for client in ("claude", "codex"):
            profile = self.home / f"{client}-state.json"
            state = json.loads(profile.read_text())
            state["plugin"].update(version="0.10.0", enabled=(client == "claude"))
            profile.write_text(json.dumps(state))
        result = self.setup("install", "floorplan", "--only=claude,codex")
        self.assertIn("claude: registered Floorplan 0.11.0", result)
        self.assertIn("codex: preserved disabled Floorplan", result)
        codex = json.loads((self.home / "codex-state.json").read_text())
        self.assertFalse(codex["plugin"]["enabled"])
        self.assertEqual(codex["plugin"]["version"], "0.10.0")

    def test_archify_layout_drift_preserves_current_package(self):
        self.setup("fetch", "archify")
        marker = self.cache / "archify" / OVERSIGHT.RECEIPT
        old = json.loads(marker.read_text()) | {"format": 0}
        marker.write_text(json.dumps(old))
        skill = self.sources / "archify/archify/SKILL.md"
        skill.write_text(
            skill.read_text().replace(
                "Run commands from your working directory.",
                "New upstream instructions.",
            )
        )
        output = self.setup("fetch", "archify", expected=1)
        self.assertIn("Review local defaults against the new pin", output)
        self.assertEqual(json.loads(marker.read_text()), old)


if __name__ == "__main__":
    unittest.main()
