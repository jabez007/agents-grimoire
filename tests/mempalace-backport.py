"""Offline checks for the temporary parser and reproducible wheel packaging."""

import base64
import csv
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "mcp"))
from mempalace_codex import codex_messages, event_turn  # noqa: E402

spec = importlib.util.spec_from_file_location(
    "build_mempalace", ROOT / "mcp/build-mempalace.py"
)
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)


def event(kind, content):
    return {
        "type": "event_msg",
        "payload": {
            "type": "item_completed",
            "item": {"type": kind, "content": content},
        },
    }


def transcript(*entries):
    return "\n".join(
        json.dumps(entry)
        for entry in [{"type": "session_meta", "payload": {}}, *entries]
    )


class ParserTests(unittest.TestCase):
    def test_new_turns_preserve_mixed_text_spans_and_exclude_synthetic_records(self):
        content = transcript(
            event("UserMessage", ["First", {"type": "text", "text": "second"}]),
            {
                "type": "response_item",
                "payload": {
                    "type": "message",
                    "role": "user",
                    "content": [{"type": "input_text", "text": "SYNTHETIC_CONTEXT"}],
                },
            },
            event("Reasoning", [{"text": "PRIVATE_REASONING"}]),
            event("CommandExecution", [{"text": "PRIVATE_TOOL_OUTPUT"}]),
            event("AgentMessage", [{"type": "Text", "text": "Answer"}, "last"]),
        )
        self.assertEqual(
            codex_messages(content),
            [("user", "First\nsecond"), ("assistant", "Answer\nlast")],
        )

    def test_legacy_and_current_turns_can_share_a_file(self):
        content = transcript(
            {
                "type": "event_msg",
                "payload": {"type": "user_message", "message": "Older question"},
            },
            {
                "type": "event_msg",
                "payload": {"type": "agent_message", "message": "Older answer"},
            },
            event("UserMessage", [{"text": "New question"}]),
            event("AgentMessage", [{"text": "New answer"}]),
        )
        self.assertEqual(
            codex_messages(content),
            [
                ("user", "Older question"),
                ("assistant", "Older answer"),
                ("user", "New question"),
                ("assistant", "New answer"),
            ],
        )

    def test_malformed_unknown_and_empty_items_are_ignored(self):
        invalid = [
            None,
            [],
            1,
            {},
            {"type": "event_msg", "payload": []},
            {"type": "event_msg", "payload": {"type": {}}},
            event({}, [{"text": "ignore"}]),
            event("UserMessage", "wrong shape"),
            event("UserMessage", [{"text": 1}, None]),
            event("AgentMessage", ["  "]),
        ]
        for entry in invalid:
            with self.subTest(entry=entry):
                self.assertIsNone(event_turn(entry))
        content = transcript(
            *invalid,
            event("UserMessage", ["Question"]),
            event("AgentMessage", ["Answer"]),
        )
        self.assertEqual(
            codex_messages(content + "\ninvalid json"),
            [("user", "Question"), ("assistant", "Answer")],
        )

    def test_incomplete_sessions_remain_unparsed(self):
        self.assertEqual(
            codex_messages(transcript(event("UserMessage", ["Only a question"]))), []
        )
        self.assertEqual(
            codex_messages(json.dumps(event("UserMessage", ["No session metadata"]))),
            [],
        )


# Stands in for upstream normalize.py: its Codex parser reads only the formats
# upstream supports, here reduced to a marker for "upstream handled it".
UPSTREAM_NORMALIZE = """from typing import Optional


def _messages_to_transcript(messages):
    return "backport:" + repr(messages)


def _try_codex_jsonl(content: str) -> Optional[str]:
    \"\"\"Upstream parser.\"\"\"
    return "upstream" if "response_item" in content else None
"""


class WheelTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="grimoire-wheel-test-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.base = self.root / "base.whl"
        version = builder.BASE_VERSION
        info = f"mempalace-{version}.dist-info/"
        with zipfile.ZipFile(self.base, "w") as archive:
            archive.writestr("mempalace/__init__.py", "")
            archive.writestr("mempalace/normalize.py", UPSTREAM_NORMALIZE)
            archive.writestr("mempalace/version.py", f'__version__ = "{version}"\n')
            archive.writestr(
                info + "METADATA", f"Name: mempalace\nVersion: {version}\n"
            )
            archive.writestr(info + "WHEEL", "Wheel-Version: 1.0\nTag: py3-none-any\n")
            archive.writestr(info + "RECORD", "old record")
            archive.writestr(info + "licenses/LICENSE", "upstream license")

    def build(self):
        digest = hashlib.sha256(self.base.read_bytes()).hexdigest()
        with patch.object(builder, "BASE_SHA256", digest):
            return builder.build(self.root / "out", self.base)

    def parse_codex(self, wheel, content):
        """Run the built wheel's Codex parser in a separate interpreter."""
        installed = self.root / "installed"
        with zipfile.ZipFile(wheel) as archive:
            archive.extractall(installed)
        script = (
            "import sys; sys.path.insert(0, sys.argv[1]);"
            "from mempalace.normalize import _try_codex_jsonl;"
            "print(_try_codex_jsonl(sys.stdin.read()))"
        )
        result = subprocess.run(
            [sys.executable, "-I", "-c", script, str(installed)],
            input=content,
            capture_output=True,
            text=True,
            check=True,
        )
        return result.stdout.strip()

    def test_patched_parser_reads_item_completed_turns(self):
        content = transcript(
            event("UserMessage", ["Question"]), event("AgentMessage", ["Answer"])
        )
        self.assertEqual(
            self.parse_codex(self.build(), content),
            "backport:[('user', 'Question'), ('assistant', 'Answer')]",
        )

    def test_patched_parser_falls_back_to_upstream_formats(self):
        content = transcript(
            {"type": "response_item", "payload": {"type": "message", "role": "user"}}
        )
        self.assertEqual(self.parse_codex(self.build(), content), "upstream")

    def test_checksum_mismatch_is_rejected_before_output(self):
        with self.assertRaisesRegex(ValueError, "checksum mismatch"):
            builder.build(self.root / "out", self.base)
        self.assertEqual(list((self.root / "out").iterdir()), [])

    def test_wheel_is_repeatable_versioned_and_has_valid_records(self):
        digest = hashlib.sha256(self.base.read_bytes()).hexdigest()
        with patch.object(builder, "BASE_SHA256", digest):
            wheel = builder.build(self.root / "out", self.base)
            first = wheel.read_bytes()
            self.assertEqual(builder.build(self.root / "out").read_bytes(), first)
        self.assertEqual(wheel.name, builder.FILENAME)
        with zipfile.ZipFile(io.BytesIO(first)) as archive:
            prefix = f"mempalace-{builder.VERSION}.dist-info/"
            self.assertIn(
                f"Version: {builder.VERSION}\n",
                archive.read(prefix + "METADATA").decode(),
            )
            self.assertIn(
                builder.VERSION, archive.read("mempalace/version.py").decode()
            )
            self.assertEqual(
                archive.read(prefix + "licenses/LICENSE"), b"upstream license"
            )
            self.assertIn(b"codex_messages", archive.read("mempalace/normalize.py"))
            self.assertIn("mempalace/_grimoire_codex.py", archive.namelist())
            receipt = json.loads(archive.read(prefix + "grimoire-backport.json"))
            self.assertEqual(receipt["upstream_revision"], builder.UPSTREAM_REVISION)
            for name, checksum, length in csv.reader(
                io.StringIO(archive.read(prefix + "RECORD").decode())
            ):
                if not checksum:
                    self.assertEqual(name, prefix + "RECORD")
                    continue
                data = archive.read(name)
                actual = (
                    base64.urlsafe_b64encode(hashlib.sha256(data).digest())
                    .decode()
                    .rstrip("=")
                )
                self.assertEqual(checksum, "sha256=" + actual)
                self.assertEqual(int(length), len(data))


if __name__ == "__main__":
    unittest.main()
