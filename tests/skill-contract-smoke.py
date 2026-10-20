#!/usr/bin/env python3
"""Check names and packaged references used by the installed skill collection."""

from pathlib import Path
import re
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]


def registered_name(path):
    frontmatter = path.read_text().split("---", 2)[1]
    match = re.search(r"^name:\s*(.+)$", frontmatter, re.MULTILINE)
    return match.group(1).strip().strip("\"'")


class SkillContractTests(unittest.TestCase):
    def test_registered_names_are_unique(self):
        paths = list((PROJECT_ROOT / "skills").glob("*/SKILL.md"))
        names = [registered_name(path) for path in paths]
        self.assertEqual(len(names), len(set(names)))

    def test_agent_skill_activations_resolve_to_registered_names(self):
        names = {
            registered_name(path)
            for path in (PROJECT_ROOT / "skills").glob("*/SKILL.md")
        }
        references = []
        for path in (PROJECT_ROOT / "agents").glob("*.md"):
            references.extend(
                (path, name)
                for name in re.findall(r"activate the `([^`]+)` skill", path.read_text())
            )
        self.assertTrue(references, "No agent skill activations were inspected")
        for path, name in references:
            with self.subTest(agent=path.name, skill=name):
                self.assertIn(name, names)

    def test_skill_reference_links_are_packaged(self):
        for path in (PROJECT_ROOT / "skills").rglob("*.md"):
            # Example output can contain links into an imaginary target project.
            body = re.sub(r"```.*?```", "", path.read_text(), flags=re.DOTALL)
            for target in re.findall(r"\[[^\]]+\]\(([^\s)]+)\)", body):
                if ":" in target or target.startswith(("#", "/")):
                    continue
                target = target.split("#", 1)[0]
                if not target:
                    continue
                with self.subTest(document=str(path.relative_to(PROJECT_ROOT)), target=target):
                    self.assertTrue((path.parent / target).exists())

    def test_direct_skill_calls_resolve(self):
        names = {
            registered_name(path)
            for path in (PROJECT_ROOT / "skills").glob("*/SKILL.md")
        }
        # The shared authority policy maps this upstream review stage to our
        # reviewer. A CLI command of the same name is not the dependency.
        local_stages = {"code-review"}
        for path in (PROJECT_ROOT / "skills").glob("*/SKILL.md"):
            for name in re.findall(r'Skill tool with\s+["`]([^"`]+)["`]', path.read_text()):
                with self.subTest(skill=path.parent.name, dependency=name):
                    self.assertIn(name, names | local_stages)

    def test_manual_workflows_have_consistent_codex_metadata(self):
        for path in (PROJECT_ROOT / "skills").glob("*/SKILL.md"):
            frontmatter = path.read_text().split("---", 2)[1]
            metadata = path.parent / "agents/openai.yaml"
            if "disable-model-invocation: true" in frontmatter:
                with self.subTest(skill=path.parent.name):
                    self.assertTrue(metadata.is_file(), "Missing Codex invocation policy")
                    self.assertRegex(metadata.read_text(), r"allow_implicit_invocation:\s*false\b")

    def test_manual_workflows_have_consistent_opencode_metadata(self):
        for path in (PROJECT_ROOT / "skills").glob("*/SKILL.md"):
            frontmatter = path.read_text().split("---", 2)[1]
            if "disable-model-invocation: true" in frontmatter:
                with self.subTest(skill=path.parent.name):
                    self.assertRegex(frontmatter, r'(?m)^  opencode/autoinvoke: "false"\s*$')
                    self.assertRegex(frontmatter, r'(?m)^  opencode/slash: "true"\s*$')


if __name__ == "__main__":
    unittest.main()
