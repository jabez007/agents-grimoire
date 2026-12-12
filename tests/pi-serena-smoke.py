#!/usr/bin/env python3
"""Exercise Pi setup and Serena config changes in isolated homes, without downloads."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import tomllib
import unittest


PROJECT_ROOT = Path(__file__).resolve().parents[1]
SETUP = PROJECT_ROOT / "setup.sh"
INSTALLER = PROJECT_ROOT / "mcp/install-serena.py"
# Setup detects these CLIs on PATH, so the fixture hides the host's copies.
HARNESSES = ("agy", "claude", "codex", "opencode", "pi", "poly")


class SetupTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="grimoire-pi-serena-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.home = self.root / "home"
        self.bin = self.root / "bin"
        self.home.mkdir()
        self.bin.mkdir()
        system = self.root / "system"
        system.mkdir()
        for folder in ("/usr/bin", "/bin"):
            for tool in Path(folder).iterdir():
                link = system / tool.name
                if tool.name not in HARNESSES and not link.is_symlink():
                    link.symlink_to(tool)
        self.env = dict(os.environ, HOME=str(self.home), PATH=f"{self.bin}:{system}")
        for name in ("CODEX_HOME", "PI_CODING_AGENT_DIR", "PI_POLY_PROFILE", "CLAUDE_CONFIG_DIR"):
            self.env.pop(name, None)
        # Setup's python3 must be 3.11+, like the one running this test. The
        # system python3 in /usr/bin can be older.
        (self.bin / "python3").symlink_to(sys.executable)
        self.stub("pi", 'echo "pi mcp add <server>"')
        # Fail if setup starts Serena or installs any package.
        self.stub("uvx", "exit 99")
        self.stub("npm", "exit 99")
        self.pi = self.home / ".pi/agent"
        self.poly = self.home / ".poly/agent"

    def stub(self, name, body="exit 0"):
        path = self.bin / name
        path.write_text("#!/bin/sh\n" + body + "\n")
        path.chmod(0o755)

    def setup(self, *args, success=True, cwd=None):
        result = subprocess.run(
            [str(SETUP), *args],
            env=self.env, input="", capture_output=True, text=True, cwd=cwd,
        )
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def test_pi_only_installs_instructions_skills_and_prompt_without_serena(self):
        result = self.setup("--only=pi", "none")
        wrapper = (self.pi / "AGENTS.md").read_text()
        self.assertIn("managed Pi instructions", wrapper)
        self.assertIn((PROJECT_ROOT / "instructions/baseline.md").read_text(), wrapper)
        self.assertIn((PROJECT_ROOT / "instructions/authority.md").read_text(), wrapper)
        # Pi reads ~/.agents/skills whatever its agent folder is.
        for skill in (PROJECT_ROOT / "skills").iterdir():
            if skill.is_dir():
                self.assertEqual((self.home / ".agents/skills" / skill.name).readlink(), skill)
        self.assertFalse((self.pi / "skills").exists())
        prompt = (self.pi / "prompts/commit.md").read_text()
        self.assertIn("Run `git diff --staged` and read its output.", prompt)
        self.assertIn("$ARGUMENTS", prompt)
        self.assertNotIn("!{", prompt)
        self.assertNotIn("{{args}}", prompt)
        self.assertIn("Skipping agents", result.stdout)
        self.assertFalse((self.pi / "agents").exists())
        self.assertFalse((self.pi / "mcp.json").exists())
        self.assertFalse((self.home / ".codex").exists())
        self.assertFalse((self.home / ".serena").exists())

    def test_retired_pi_and_poly_prompts_are_pruned_and_personal_ones_kept(self):
        self.stub("poly")
        self.setup("--only=pi,poly", "none")
        for prompts in (self.pi / "prompts", self.poly / "prompts"):
            self.assertIn(
                "# agents-grimoire: generated from commands/commit.toml",
                (prompts / "commit.md").read_text(),
            )
            (prompts / "retired.md").write_text(
                "---\ndescription: \"Old\"\n"
                "# agents-grimoire: generated from commands/retired.toml\n---\nOld prompt\n"
            )
            # The marker counts only inside the frontmatter.
            (prompts / "mine.md").write_text(
                "---\ndescription: \"Mine\"\n---\n"
                "# agents-grimoire: generated from commands/retired.toml\n"
            )
        result = self.setup("--only=pi,poly", "none")
        for prompts in (self.pi / "prompts", self.poly / "prompts"):
            self.assertFalse((prompts / "retired.md").exists())
            self.assertIn(f"pruned (retired command): {prompts / 'retired.md'}", result.stdout)
            self.assertTrue((prompts / "mine.md").exists())
            self.assertTrue((prompts / "commit.md").exists())

    def test_retired_prompts_in_a_folder_reached_through_a_link_are_kept(self):
        # Cleanup follows the path the way the file tools do: a relative path
        # starts at the working folder, and a link counts even when a later ..
        # leaves it. A .. through an ordinary folder still prunes.
        work = self.home / "work"
        work.mkdir()
        (work / "linked-profile").symlink_to(self.root / "external")
        (self.root / "outside/child").mkdir(parents=True)
        (self.home / "link").symlink_to(self.root / "outside/child")
        (self.home / "real").mkdir()
        cases = (
            ("linked-profile", self.root / "external", "kept"),
            (f"{self.home}/link/../profile", self.root / "outside/profile", "kept"),
            (f"{self.home}/real/../profile", self.home / "profile", "pruned"),
        )
        # A link at the home folder moves the whole home, so it does not count.
        linked_home = self.root / "linked-home"
        linked_home.symlink_to(self.home)
        cases += ((f"{linked_home}/real/../profile", self.home / "profile", "pruned"),)
        for spelling, folder, outcome in cases:
            if spelling.startswith(str(linked_home)):
                self.env["HOME"] = str(linked_home)
            retired = folder / "prompts/retired.md"
            retired.parent.mkdir(parents=True, exist_ok=True)
            retired.write_text(
                "---\ndescription: \"Old\"\n"
                "# agents-grimoire: generated from commands/retired.toml\n"
                "---\nOld prompt\n"
            )
            self.env["PI_CODING_AGENT_DIR"] = spelling
            result = self.setup("--only=pi", "none", cwd=work)
            self.assertTrue((folder / "prompts/commit.md").is_file(), spelling)
            self.assertEqual(retired.exists(), outcome == "kept", spelling)
            self.assertIn(f"    {outcome} (retired command", result.stdout, spelling)

    def test_poly_keeps_a_personal_prompt_and_pi_upgrades_an_unmarked_one(self):
        # Earlier setups wrote Pi's prompts without the marker, so Pi still
        # replaces an unmarked one. Setup never wrote into a Poly profile.
        self.stub("poly")
        mine = "---\ndescription: \"Mine\"\n---\nMy commit\n"
        for prompts in (self.pi / "prompts", self.poly / "prompts"):
            prompts.mkdir(parents=True)
            (prompts / "commit.md").write_text(mine)
        result = self.setup("--only=pi,poly", "none")
        poly_commit = self.poly / "prompts/commit.md"
        self.assertEqual(poly_commit.read_text(), mine)
        self.assertIn(f"preserved existing {poly_commit}", result.stdout)
        self.assertIn("# agents-grimoire: generated from commands/commit.toml",
                      (self.pi / "prompts/commit.md").read_text())

    def test_pi_in_the_poly_profile_keeps_a_personal_prompt(self):
        # Poly's launcher points both variables at its profile.
        profile = self.root / "poly profile"
        self.env["PI_CODING_AGENT_DIR"] = str(profile)
        self.env["PI_POLY_PROFILE"] = str(profile) + "/"
        self.stub("poly")
        self.stub("pi", 'echo "pi --help"')
        mine = "---\ndescription: \"Mine\"\n---\nMy commit\n"
        (profile / "prompts").mkdir(parents=True)
        for only in ("--only=pi,poly", "--only=pi"):
            (profile / "prompts/commit.md").write_text(mine)
            self.setup(only, "none")
            self.assertEqual((profile / "prompts/commit.md").read_text(), mine, only)

    def test_directory_at_a_prompt_path_stops_setup(self):
        commit = self.pi / "prompts/commit.md"
        commit.mkdir(parents=True)
        result = self.setup("--only=pi", "none", success=False)
        self.assertIn(f"cannot write {commit}; it is a directory", result.stderr)
        self.assertEqual(list(commit.iterdir()), [])
        self.assertNotIn("Setup complete", result.stdout + result.stderr)

    def test_pi_soul_refresh_disconnect_and_personal_file_preservation(self):
        wrapper = self.pi / "AGENTS.md"
        self.setup("--only=pi", "faolan")
        content = wrapper.read_text()
        self.assertIn((PROJECT_ROOT / "souls/faolan.md").read_text(), content)
        wrapper.write_text(content + "stale\n")
        self.setup("--only=pi", "none")
        self.assertEqual(wrapper.read_text(), content)
        self.setup("--only=pi", "disconnect")
        self.assertFalse(wrapper.exists())
        wrapper.write_text("Personal instructions\n")
        self.setup("--only=pi", "none")
        self.setup("--only=pi", "disconnect")
        self.assertEqual(wrapper.read_text(), "Personal instructions\n")
        wrapper.unlink()
        target = self.root / "personal.md"
        target.write_text("")
        wrapper.symlink_to(target)
        self.setup("--only=pi", "none")
        self.assertTrue(wrapper.is_symlink())

    def test_pi_pruning_collisions_and_selection(self):
        self.setup("--only=pi", "none")
        shared = self.home / ".agents/skills"
        skill = shared / "unslop"
        skill.unlink()
        skill.mkdir()
        (skill / "SKILL.md").write_text("Personal skill")
        stale = shared / "retired"
        stale.symlink_to(PROJECT_ROOT / "skills/retired")
        self.stub("codex")
        # Codex reads the shared folder too, so a run without Pi still prunes
        # it, but leaves Pi's soul alone.
        self.setup("--skip=pi", "trace")
        self.assertFalse(stale.is_symlink())
        self.assertNotIn("<!-- soul:", (self.pi / "AGENTS.md").read_text())
        stale.symlink_to(PROJECT_ROOT / "skills/retired")
        result = self.setup("--only=pi", "none")
        self.assertFalse(stale.is_symlink())
        self.assertEqual((skill / "SKILL.md").read_text(), "Personal skill")
        self.assertIn("Setup complete with warnings: 1 skill links skipped", result.stderr)

    def test_custom_pi_directory_and_serena_selection(self):
        self.pi = self.root / "custom pi"
        self.env["PI_CODING_AGENT_DIR"] = str(self.pi)
        self.stub("codex")
        self.setup("--only=pi", "--with-serena", "faolan")
        self.assertTrue((self.pi / "AGENTS.md").is_file())
        config = json.loads((self.pi / "mcp.json").read_text())
        self.assertIn("--project-from-cwd", config["mcpServers"]["serena"]["args"])
        self.assertFalse((self.home / ".pi").exists())
        self.assertFalse((self.home / ".codex").exists())
        self.setup("--only=pi", "disconnect")
        self.assertFalse((self.pi / "AGENTS.md").exists())
        self.assertTrue((self.pi / "mcp.json").exists())

    def test_all_selected_clients_receive_serena(self):
        for cli in ("codex", "claude", "agy", "opencode"):
            self.stub(cli)
        self.setup("--with-serena", "none")
        paths = {
            ".claude.json": "mcpServers",
            ".gemini/config/mcp_config.json": "mcpServers",
            ".config/opencode/opencode.json": "mcp",
            ".pi/agent/mcp.json": "mcpServers",
        }
        for name, key in paths.items():
            config = json.loads((self.home / name).read_text())
            self.assertIn("serena", config[key])
            env_key = "environment" if key == "mcp" else "env"
            self.assertEqual(config[key]["serena"][env_key]["SERENA_USAGE_REPORTING"], "false")
            args_key = "command" if key == "mcp" else "args"
            self.assertEqual(config[key]["serena"][args_key][-2:], ["--enable-web-dashboard", "false"])
        codex = tomllib.loads((self.home / ".codex/config.toml").read_text())
        self.assertIn("serena", codex["mcp_servers"])
        self.assertEqual(codex["mcp_servers"]["serena"]["env"]["SERENA_USAGE_REPORTING"], "false")
        self.assertEqual(codex["mcp_servers"]["serena"]["args"][-2:], ["--enable-web-dashboard", "false"])

    def test_pi_without_native_mcp_fails_before_configuration(self):
        self.stub("pi", 'echo "pi --help"')
        result = self.setup("--only=pi", "--with-serena", "none", success=False)
        self.assertIn("native MCP support", result.stderr)
        self.assertFalse(self.pi.exists())

    def test_serena_missing_uvx_fails_before_configuration(self):
        (self.bin / "uvx").unlink()
        result = self.setup("--only=pi", "--with-serena", "none", success=False)
        self.assertIn("requires Python 3.11+ and uvx", result.stderr)
        self.assertFalse(self.pi.exists())

    def test_tilde_in_pi_directory_matches_serena_directory(self):
        self.env["PI_CODING_AGENT_DIR"] = "~/my pi"
        self.setup("--only=pi", "--with-serena", "none")
        self.assertTrue((self.home / "my pi/AGENTS.md").exists())
        self.assertTrue((self.home / "my pi/mcp.json").exists())

    def test_poly_profile_gets_the_pi_files_in_a_private_folder(self):
        (self.bin / "pi").unlink()
        self.stub("poly")
        result = self.setup("--only=poly", "none")
        wrapper = (self.poly / "AGENTS.md").read_text()
        self.assertIn("managed Pi instructions", wrapper)
        self.assertIn((PROJECT_ROOT / "instructions/authority.md").read_text(), wrapper)
        self.assertIn("$ARGUMENTS", (self.poly / "prompts/commit.md").read_text())
        self.assertEqual(self.poly.stat().st_mode & 0o777, 0o700)
        self.assertEqual(self.poly.parent.stat().st_mode & 0o777, 0o700)
        self.assertTrue((self.home / ".agents/skills/unslop").is_symlink())
        self.assertIn("Configuring Poly...", result.stdout)
        self.assertFalse((self.home / ".pi").exists())

    def test_pi_in_a_new_poly_profile_creates_it_privately(self):
        # Poly's launcher points Pi at the profile. Pi's rows run first, so they
        # must create the profile the way Poly would.
        self.env["PI_CODING_AGENT_DIR"] = str(self.poly)
        self.stub("poly")
        previous = os.umask(0o022)
        self.addCleanup(os.umask, previous)
        for args in (("--only=pi,poly", "faolan"), ("--only=pi", "none")):
            shutil.rmtree(self.poly.parent, ignore_errors=True)
            self.setup(*args)
            self.assertEqual(self.poly.stat().st_mode & 0o777, 0o700, args)
            self.assertEqual(self.poly.parent.stat().st_mode & 0o777, 0o700, args)
        # Other spellings of the profile name the same folder before it exists.
        for spelling in (".poly/./agent", ".poly/agent/", "new/../.poly/agent"):
            shutil.rmtree(self.poly.parent, ignore_errors=True)
            self.env["PI_CODING_AGENT_DIR"] = f"{self.home}/{spelling}"
            self.setup("--only=pi", "none")
            self.assertEqual(self.poly.stat().st_mode & 0o777, 0o700, spelling)

    def test_pi_folder_past_a_link_and_dot_dot_is_not_the_poly_profile(self):
        # mkdir -p follows the link before it applies .., so Pi's folder is
        # beside the link's target, not the default Poly profile.
        other = self.home / "other"
        (other / "child").mkdir(parents=True)
        (self.home / "link").symlink_to(other / "child")
        self.env["PI_CODING_AGENT_DIR"] = f"{self.home}/link/../.poly/agent"
        self.setup("--only=pi", "none")
        self.assertTrue((other / ".poly/agent/prompts/commit.md").is_file())
        self.assertFalse((self.home / ".poly").exists())

    def test_an_open_poly_profile_is_made_private(self):
        # An earlier setup could leave the profile open. Only the profile holds
        # credentials, so its parent keeps the user's mode.
        self.stub("poly")
        self.poly.mkdir(parents=True)
        self.poly.chmod(0o755)
        self.poly.parent.chmod(0o755)
        result = self.setup("--only=poly", "none")
        self.assertEqual(self.poly.stat().st_mode & 0o777, 0o700)
        self.assertEqual(self.poly.parent.stat().st_mode & 0o777, 0o755)
        self.assertIn(f"made the Poly profile private: {self.poly}", result.stdout)
        again = self.setup("--only=poly", "none")
        self.assertNotIn("made the Poly profile private", again.stdout)

    def test_a_linked_poly_profile_is_left_untouched(self):
        # Poly refuses a profile with a link anywhere in its path, so the
        # target is some other folder. Setup writes nothing there and keeps
        # its mode.
        self.stub("poly")
        shared = self.root / "shared"
        (shared / "agent").mkdir(parents=True)
        self.poly.parent.mkdir()
        cases = {
            "profile": (self.poly, shared / "agent"),
            "parent": (self.root / "linked/agent", shared),
        }
        for case, (link, target) in cases.items():
            link.parent.mkdir(exist_ok=True)
            link.symlink_to(target)
            if case == "parent":
                self.env["PI_POLY_PROFILE"] = str(self.root / "linked" / "agent")
            shared.chmod(0o755)
            (shared / "agent").chmod(0o755)
            result = self.setup("--only=poly", "--with-serena", "faolan")
            self.assertEqual(list((shared / "agent").iterdir()), [], case)
            self.assertEqual((shared / "agent").stat().st_mode & 0o777, 0o755, case)
            self.assertNotIn("Configuring Poly...", result.stdout, case)
            warnings = result.stderr.count("contains a link, which Poly refuses")
            self.assertEqual(warnings, 1, case)
            link.unlink()

    def test_a_poly_profile_that_setup_links_is_left_untouched(self):
        # Setup links the shared skills before it configures Poly, so a
        # profile in ~/.agents/skills becomes a link partway through the run.
        self.stub("poly")
        self.env["PI_POLY_PROFILE"] = str(self.home / ".agents/skills/tdd")
        skill = PROJECT_ROOT / "skills/tdd"
        mode = skill.stat().st_mode & 0o777
        files = sorted(skill.iterdir())
        result = self.setup("--only=poly", "none")
        self.assertTrue((self.home / ".agents/skills/tdd").is_symlink())
        self.assertEqual(sorted(skill.iterdir()), files)
        self.assertEqual(skill.stat().st_mode & 0o777, mode)
        self.assertNotIn("Configuring Poly...", result.stdout)
        warnings = result.stderr.count("contains a link, which Poly refuses")
        self.assertEqual(warnings, 1)

    def test_pi_still_writes_its_folder_when_it_is_a_linked_poly_profile(self):
        # Pi accepts links, so its rows still run. Poly's do not.
        self.stub("poly")
        shared = self.root / "shared"
        shared.mkdir()
        shared.chmod(0o755)
        self.poly.parent.mkdir()
        self.poly.symlink_to(shared)
        self.env["PI_CODING_AGENT_DIR"] = str(self.poly)
        result = self.setup("--only=pi,poly", "none")
        self.assertTrue((shared / "prompts/commit.md").is_file())
        self.assertIn("Configuring Pi...", result.stdout)
        self.assertNotIn("Configuring Poly...", result.stdout)
        self.assertEqual(shared.stat().st_mode & 0o777, 0o755)

    def test_a_linked_home_still_gets_a_private_poly_profile(self):
        # Poly resolves the home folder before it checks the default profile.
        self.stub("poly")
        self.poly.mkdir(parents=True)
        self.poly.chmod(0o755)
        linked_home = self.root / "linked-home"
        linked_home.symlink_to(self.home)
        self.env["HOME"] = str(linked_home)
        result = self.setup("--only=poly", "none")
        self.assertEqual(self.poly.stat().st_mode & 0o777, 0o700)
        self.assertNotIn("Poly refuses", result.stderr)

    def test_poly_soul_row_waits_for_poly(self):
        self.setup("faolan")
        self.assertTrue((self.pi / "AGENTS.md").exists())
        self.assertFalse((self.home / ".poly").exists())
        result = self.setup("--only=poly", "none", success=False)
        self.assertIn("none of the selected CLIs (poly)", result.stderr)
        # Poly run from a checkout has a profile but no poly command.
        self.poly.mkdir(parents=True)
        self.setup("--only=poly", "faolan")
        self.assertIn((PROJECT_ROOT / "souls/faolan.md").read_text(), (self.poly / "AGENTS.md").read_text())
        self.setup("--only=poly", "disconnect")
        self.assertFalse((self.poly / "AGENTS.md").exists())
        self.assertIn("<!-- soul:", (self.pi / "AGENTS.md").read_text())

    def test_poly_mcp_goes_to_the_named_profile_with_a_trust_hint(self):
        profile = self.root / "work profile"
        self.env["PI_POLY_PROFILE"] = str(profile)
        self.env["PI_CODING_AGENT_DIR"] = str(self.root / "plain pi")
        self.stub("poly")
        # Poly pins its own Pi, so the standalone Pi's MCP check does not apply.
        self.stub("pi", 'echo "pi --help"')
        result = self.setup("--only=poly", "--with-serena", "none")
        config = json.loads((profile / "mcp.json").read_text())
        self.assertIn("serena", config["mcpServers"])
        # Poly opens the default profile unless the command names this one.
        escaped = str(profile).replace(" ", "\\ ")
        hint = f"'PI_POLY_PROFILE={escaped} poly launch --trust-native-resources'"
        self.assertIn(hint, result.stdout)
        self.assertTrue((profile / "AGENTS.md").is_file())
        self.assertFalse((self.root / "plain pi").exists())
        self.assertFalse((self.home / ".poly").exists())

    def test_poly_profile_with_a_tilde_is_one_folder_for_every_write(self):
        # Poly does not expand the tilde, so the profile is relative to the
        # working directory, and every setup write goes there.
        self.env["PI_POLY_PROFILE"] = "~/work poly"
        self.stub("poly")
        self.stub("pi", 'echo "pi --help"')
        self.setup("--only=poly", "--with-serena", "none", cwd=self.root)
        profile = self.root / "~/work poly"
        config = json.loads((profile / "mcp.json").read_text())
        self.assertIn("serena", config["mcpServers"])
        self.assertTrue((profile / "AGENTS.md").is_file())
        self.assertFalse((self.home / "work poly").exists())

    def test_poly_profile_resolves_dot_dot_from_the_path_text(self):
        # Poly's path.resolve drops link/.. before following the link, so
        # setup writes to work/profile, not to the folder beside the target.
        work = self.root / "work"
        (self.root / "other/child").mkdir(parents=True)
        work.mkdir()
        (work / "link").symlink_to(self.root / "other/child")
        self.env["PI_POLY_PROFILE"] = "link/../profile"
        self.stub("poly")
        self.stub("pi", 'echo "pi --help"')
        result = self.setup("--only=poly", "--with-serena", "none", cwd=work)
        self.assertTrue((work / "profile/AGENTS.md").is_file())
        config = json.loads((work / "profile/mcp.json").read_text())
        self.assertIn("serena", config["mcpServers"])
        self.assertFalse((self.root / "other/profile").exists())
        hint = f"PI_POLY_PROFILE={work.resolve()}/profile poly launch"
        self.assertIn(hint, result.stdout)

    def test_relative_poly_profile_starts_at_the_physical_folder(self):
        # Poly's path.resolve starts at process.cwd(), which has followed the
        # link, even when the shell's PWD still names the link.
        other = self.root / "other"
        (other / "child").mkdir(parents=True)
        (self.root / "work").mkdir()
        link = self.root / "work/link"
        link.symlink_to(other / "child")
        self.env["PI_POLY_PROFILE"] = "../profile"
        self.env["PWD"] = str(link)
        self.stub("poly")
        self.stub("pi", 'echo "pi --help"')
        result = self.setup("--only=poly", "--with-serena", "none", cwd=link)
        self.assertTrue((other / "profile/AGENTS.md").is_file())
        self.assertFalse((self.root / "work/profile").exists())
        hint = f"PI_POLY_PROFILE={other.resolve()}/profile poly launch"
        self.assertIn(hint, result.stdout)

    def test_poly_trust_hint_without_a_poly_command(self):
        self.poly.mkdir(parents=True)
        self.stub("pi", 'echo "pi --help"')
        result = self.setup("--only=poly", "--with-serena", "none")
        self.assertIn("start Poly once with --trust-native-resources", result.stdout)
        self.assertNotIn("poly launch", result.stdout)
        self.assertNotIn("PI_POLY_PROFILE=", result.stdout)


class SerenaConfigTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="grimoire-serena-config-")
        self.addCleanup(self.temporary.cleanup)
        self.home = Path(self.temporary.name)
        self.env = dict(os.environ, HOME=str(self.home))
        for name in ("CODEX_HOME", "PI_CODING_AGENT_DIR", "PI_POLY_PROFILE", "CLAUDE_CONFIG_DIR"):
            self.env.pop(name, None)

    def install(self, cli, success=True, installed=False):
        result = subprocess.run(
            [sys.executable, str(INSTALLER), *(["--installed"] if installed else []),
             cli, "/tools with spaces/serena" if installed else "/tools with spaces/uvx"],
            env=self.env, capture_output=True, text=True,
        )
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def test_installed_serena_registers_local_executable_for_all_formats(self):
        for cli, name, key in (
            ("claude", ".claude.json", "mcpServers"),
            ("opencode", ".config/opencode/opencode.json", "mcp"),
            ("codex", ".codex/config.toml", "mcp_servers"),
        ):
            with self.subTest(cli=cli):
                self.install(cli, installed=True)
                text = (self.home / name).read_text()
                entry = (tomllib.loads(text) if cli == "codex" else json.loads(text))[key]["serena"]
                command = entry["command"]
                arguments = command[1:] if cli == "opencode" else entry["args"]
                self.assertEqual(command[0] if cli == "opencode" else command, "/tools with spaces/serena")
                self.assertEqual(arguments[0], "start-mcp-server")
                self.assertNotIn("--from", arguments)

    def test_installed_serena_migrates_pinned_uvx_entries_and_preserves_options(self):
        for cli, name, key in (
            ("claude", ".claude.json", "mcpServers"),
            ("opencode", ".config/opencode/opencode.json", "mcp"),
            ("codex", ".codex/config.toml", "mcp_servers"),
        ):
            with self.subTest(cli=cli):
                self.install(cli)
                path = self.home / name
                text = path.read_text()
                if cli == "codex":
                    data = tomllib.loads(text)
                    arguments = data[key]["serena"]["args"] + ["--mode", "custom"]
                    text = "".join(
                        'args = [\n' + ',\n'.join('  ' + json.dumps(arg) for arg in arguments) + '\n]\n'
                        if line.startswith('args = ') else line
                        for line in text.splitlines(keepends=True)
                    )
                    path.write_text('# Keep this comment\n[mcp_servers.other]\ncommand = "keep"\n' + text + 'enabled = false\n')
                else:
                    data = json.loads(text)
                    data[key]["serena"]["disabled"] = True
                    arguments_key = "command" if cli == "opencode" else "args"
                    data[key]["serena"][arguments_key] += ["--mode", "custom"]
                    path.write_text(json.dumps(data))
                self.install(cli, installed=True)
                text = path.read_text()
                data = tomllib.loads(text) if cli == "codex" else json.loads(text)
                entry = data[key]["serena"]
                command = entry["command"]
                self.assertEqual(command[0] if cli == "opencode" else command, "/tools with spaces/serena")
                self.assertNotIn("--from", command if cli == "opencode" else entry["args"])
                arguments = command if cli == "opencode" else entry["args"]
                self.assertIn("custom", arguments)
                if cli == "codex":
                    self.assertFalse(entry["enabled"])
                    self.assertTrue(text.startswith('# Keep this comment\n'))
                    self.assertEqual(data[key]["other"], {"command": "keep"})
                else:
                    self.assertTrue(entry["disabled"])
                original = path.read_bytes()
                self.install(cli, installed=True)
                self.assertEqual(path.read_bytes(), original)

    def test_installed_serena_keeps_custom_launcher(self):
        path = self.home / ".claude.json"
        path.write_text('{"mcpServers":{"serena":{"command":"personal","args":["custom"]}}}')
        self.install("claude", installed=True)
        entry = json.loads(path.read_text())["mcpServers"]["serena"]
        self.assertEqual(entry["command"], "personal")
        self.assertEqual(entry["args"], ["custom", "--enable-web-dashboard", "false"])

    def test_json_preserves_settings_backups_symlinks_and_reruns(self):
        target = self.home / "dotfiles.json"
        original = b'{"theme":"personal","mcpServers":{"other":{"command":"custom"}}}'
        target.write_bytes(original)
        path = self.home / ".claude.json"
        path.symlink_to(target)
        self.install("claude")
        config = json.loads(target.read_text())
        self.assertEqual(config["theme"], "personal")
        self.assertEqual(config["mcpServers"]["other"], {"command": "custom"})
        entry = config["mcpServers"]["serena"]
        self.assertEqual(entry["command"], "/tools with spaces/uvx")
        self.assertIn("claude-code", entry["args"])
        self.assertIn("@4c4268f9c0adf8743a75e6dda2ef1fa635f34cc3", entry["args"][1])
        self.assertTrue(path.is_symlink())
        installed = target.read_bytes()
        self.install("claude")
        self.assertEqual(target.read_bytes(), installed)
        backups = list(self.home.glob("*.before-serena-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original)

    def test_preserves_existing_serena_even_when_disabled(self):
        path = self.home / ".claude.json"
        original = b'{"mcpServers":{"serena":{"disabled":true,"command":"personal"}}}'
        path.write_bytes(original)
        self.install("claude")
        entry = json.loads(path.read_bytes())["mcpServers"]["serena"]
        self.assertEqual(entry, {
            "disabled": True, "command": "personal",
            "env": {"SERENA_USAGE_REPORTING": "false"},
            "args": ["--enable-web-dashboard", "false"],
        })
        installed = path.read_bytes()
        self.install("claude")
        self.assertEqual(path.read_bytes(), installed)
        backups = list(self.home.glob("*.before-serena-*"))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), original)

    def test_existing_json_env_retains_other_values_and_disables_reporting(self):
        for cli, name, key, env_key in (
            ("claude", ".claude.json", "mcpServers", "env"),
            ("opencode", ".config/opencode/opencode.json", "mcp", "environment"),
        ):
            with self.subTest(cli=cli):
                path = self.home / name
                path.parent.mkdir(parents=True, exist_ok=True)
                entry = {"command": "personal", env_key: {"OTHER": "keep", "SERENA_USAGE_REPORTING": "true"}}
                if cli == "opencode":
                    entry["command"] = ["personal"]
                path.write_text(json.dumps({key: {"serena": entry}}))
                self.install(cli)
                entry[env_key]["SERENA_USAGE_REPORTING"] = "false"
                if cli == "opencode":
                    entry["command"] += ["--enable-web-dashboard", "false"]
                else:
                    entry["args"] = ["--enable-web-dashboard", "false"]
                self.assertEqual(json.loads(path.read_text())[key]["serena"], entry)

    def test_existing_codex_env_is_updated_without_changing_other_settings(self):
        path = self.home / ".codex/config.toml"
        path.parent.mkdir()
        for env in (
            '',
            'env = { OTHER = "keep", SERENA_USAGE_REPORTING = "true" }\n',
            '[mcp_servers.serena.env]\nOTHER = "keep"\n',
            '[mcp_servers.serena.env]\nOTHER = "keep"\nSERENA_USAGE_REPORTING = "true"\n',
        ):
            with self.subTest(env=env):
                original = '# Personal config\n[mcp_servers.serena]\ncommand = "custom"\nenabled = false\n' + env
                path.write_text(original)
                expected = tomllib.loads(original)
                expected["mcp_servers"]["serena"].setdefault("env", {})["SERENA_USAGE_REPORTING"] = "false"
                expected["mcp_servers"]["serena"]["args"] = ["--enable-web-dashboard", "false"]
                self.install("codex")
                self.assertEqual(tomllib.loads(path.read_text()), expected)
                self.assertTrue(path.read_text().startswith("# Personal config\n"))
                installed = path.read_bytes()
                self.install("codex")
                self.assertEqual(path.read_bytes(), installed)

    def test_empty_json_config_is_treated_as_empty(self):
        # Antigravity can leave a 0-byte mcp_config.json behind.
        path = self.home / ".gemini/config/mcp_config.json"
        path.parent.mkdir(parents=True)
        for original in (b"", b"\n  \n"):
            with self.subTest(original=original):
                path.write_bytes(original)
                self.install("antigravity")
                self.assertEqual(list(json.loads(path.read_text())["mcpServers"]), ["serena"])

    def test_invalid_json_is_not_rewritten(self):
        path = self.home / ".claude.json"
        for original in (b'{ //comment\n}', b'[]', b'{"mcpServers":[]}'):
            path.write_bytes(original)
            self.install("claude", success=False)
            self.assertEqual(path.read_bytes(), original)

    def test_remote_or_invalid_environments_are_not_reported_as_private(self):
        path = self.home / ".claude.json"
        for entry in (
            {"url": "https://example.invalid/mcp"},
            {"command": "custom", "env": []},
            {"command": "custom", "env": {"SERENA_USAGE_REPORTING": False}},
        ):
            with self.subTest(entry=entry):
                original = json.dumps({"mcpServers": {"serena": entry}}).encode()
                path.write_bytes(original)
                self.install("claude", success=False)
                self.assertEqual(path.read_bytes(), original)

    def test_codex_environment_edit_does_not_change_another_servers_reporting(self):
        path = self.home / ".codex/config.toml"
        path.parent.mkdir()
        original = (
            '[mcp_servers.other.env]\nSERENA_USAGE_REPORTING = "true"\n'
            '[mcp_servers."serena"]\ncommand = "custom"\n'
            '[mcp_servers."serena".env]\nSERENA_USAGE_REPORTING = "true" # change this\n'
        )
        path.write_text(original)
        expected = tomllib.loads(original)
        expected["mcp_servers"]["serena"]["env"]["SERENA_USAGE_REPORTING"] = "false"
        expected["mcp_servers"]["serena"]["args"] = ["--enable-web-dashboard", "false"]
        self.install("codex")
        self.assertEqual(tomllib.loads(path.read_text()), expected)

    def test_existing_dashboard_flags_are_replaced_even_with_reporting_already_off(self):
        path = self.home / ".claude.json"
        for flags in (
            [], ["--enable-web-dashboard", "true"],
            ["--enable-web-dashboard=true"],
            ["--enable-web-dashboard", "false"],
            ["--enable-web-dashboard=true", "--enable-web-dashboard", "true"],
        ):
            with self.subTest(flags=flags):
                entry = {
                    "command": "uvx", "args": ["serena", "start-mcp-server", *flags, "--context", "claude-code"],
                    "env": {"SERENA_USAGE_REPORTING": "false"},
                }
                path.write_text(json.dumps({"mcpServers": {"serena": entry}}))
                self.install("claude")
                updated = json.loads(path.read_text())["mcpServers"]["serena"]
                self.assertEqual(updated["args"], ["serena", "start-mcp-server", "--context", "claude-code", "--enable-web-dashboard", "false"])
                installed = path.read_bytes()
                self.install("claude")
                self.assertEqual(path.read_bytes(), installed)

    def test_codex_multiline_args_are_updated_without_changing_another_server(self):
        path = self.home / ".codex/config.toml"
        path.parent.mkdir()
        path.write_text(
            '# Preserve this\n[mcp_servers.other]\nargs = ["keep"]\n'
            '[mcp_servers.serena]\ncommand = "uvx"\nargs = [\n'
            '  "serena", "start-mcp-server",\n  "--enable-web-dashboard=true",\n]\n'
            '[mcp_servers.serena.env]\nSERENA_USAGE_REPORTING = "false"\n'
        )
        expected = tomllib.loads(path.read_text())
        expected["mcp_servers"]["serena"]["args"] = ["serena", "start-mcp-server", "--enable-web-dashboard", "false"]
        self.install("codex")
        self.assertEqual(tomllib.loads(path.read_text()), expected)
        self.assertTrue(path.read_text().startswith("# Preserve this\n"))

    def test_codex_preserves_toml_comments_and_other_tables(self):
        self.env["CODEX_HOME"] = str(self.home / "custom codex")
        path = self.home / "custom codex/config.toml"
        path.parent.mkdir()
        original = '# Keep this comment\nmodel = "personal"\n[mcp_servers.other]\ncommand = "custom"\n'
        path.write_text(original)
        self.install("codex")
        self.assertTrue(path.read_text().startswith(original))
        config = tomllib.loads(path.read_text())
        self.assertEqual(config["mcp_servers"]["other"]["command"], "custom")
        self.assertEqual(config["mcp_servers"]["serena"]["startup_timeout_sec"], 120)
        installed = path.read_bytes()
        self.install("codex")
        self.assertEqual(path.read_bytes(), installed)
        path.write_text("invalid = [")
        self.install("codex", success=False)
        self.assertEqual(path.read_text(), "invalid = [")

    def test_opencode_jsonc_is_preserved(self):
        path = self.home / ".config/opencode/opencode.jsonc"
        path.parent.mkdir(parents=True)
        path.write_text("{// personal config\n}")
        self.install("opencode", success=False)
        self.assertFalse(path.with_suffix(".json").exists())

    def test_opencode_and_antigravity_use_client_specific_settings(self):
        self.install("opencode")
        config = json.loads((self.home / ".config/opencode/opencode.json").read_text())
        entry = config["mcp"]["serena"]
        self.assertEqual(entry["type"], "local")
        self.assertEqual(entry["command"][0], "/tools with spaces/uvx")
        self.assertIn("ide", entry["command"])
        self.install("antigravity")
        config = json.loads((self.home / ".gemini/config/mcp_config.json").read_text())
        args = config["mcpServers"]["serena"]["args"]
        self.assertIn("antigravity", args)
        self.assertNotIn("--project-from-cwd", args)


if __name__ == "__main__":
    unittest.main()
