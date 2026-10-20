#!/usr/bin/env python3
"""Execute the verification example and a mixed-writer SQLite migration pilot."""

from contextlib import closing
import json
from pathlib import Path
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]


class VerificationPilotTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="grimoire-verification-pilot-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.skill = self.root / "project/.agents/skills/verify-grimoire"
        shutil.copytree(PROJECT_ROOT / "tests/fixtures/verify-grimoire", self.skill)
        self.helper = self.skill / "scripts/control.py"
        self.state = self.root / "state"
        self.evidence = self.root / "evidence"

    def control(self, command, success=True):
        result = subprocess.run(
            [sys.executable, str(self.helper), command, "--source", str(PROJECT_ROOT),
             "--state", str(self.state), "--evidence", str(self.evidence)],
            capture_output=True, text=True, timeout=100,
        )
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def test_installed_skill_executes_workflow_and_retains_evidence(self):
        self.assertTrue(self.helper.stat().st_mode & 0o111)
        self.control("launch")
        self.control("doctor")
        self.control("drive")
        proof = json.loads((self.evidence / "proof.json").read_text())
        self.assertEqual(proof["exit_code"], 0)
        self.assertTrue({"retro", "writing-for-agents", "create-verification-skill",
                         "deprecation-and-migration"}.issubset(proof["skills"]))
        self.assertIn("--only=pi", proof["command"])
        self.assertTrue(proof["authority_matches"])
        self.assertTrue(proof["unselected_clients_untouched"])
        original_proof = (self.evidence / "proof.json").read_bytes()
        self.control("cleanup")
        self.assertFalse(self.state.exists())
        self.assertEqual((self.evidence / "proof.json").read_bytes(), original_proof)
        self.assertEqual((self.evidence / "exit-code.txt").read_text(), "0")

    def test_cleanup_preserves_an_unowned_directory(self):
        self.state.mkdir()
        sentinel = self.state / "personal.txt"
        sentinel.write_text("preserve")
        self.control("cleanup", success=False)
        self.assertEqual(sentinel.read_text(), "preserve")

    def test_launch_rejects_evidence_inside_disposable_state(self):
        self.evidence = self.state / "evidence"
        self.control("launch", success=False)
        self.assertFalse(self.state.exists())

    def test_failed_drive_keeps_diagnostics_through_cleanup(self):
        self.control("launch")
        # A personal file blocks the install path without touching real config.
        (self.state / "home/.pi").write_text("personal content")
        self.control("drive", success=False)
        self.assertNotEqual((self.evidence / "exit-code.txt").read_text(), "0")
        self.assertTrue((self.evidence / "stderr.txt").read_text())
        self.assertFalse((self.evidence / "proof.json").exists())
        self.control("cleanup")
        self.assertTrue((self.evidence / "stderr.txt").is_file())
        self.assertFalse(self.state.exists())


class MigrationPilotTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="grimoire-migration-pilot-")
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.path = self.root / "contacts.db"
        self.database = sqlite3.connect(self.path)
        self.addCleanup(self.database.close)
        self.database.execute("CREATE TABLE contacts (id INTEGER PRIMARY KEY, name TEXT NOT NULL)")
        self.database.executemany("INSERT INTO contacts VALUES (?, ?)", [(1, "Ada"), (2, "Turing")])
        self.database.commit()

    def consume(self, column, path=None):
        # These are fixed fixture queries, not application-provided SQL.
        queries = {"name": "SELECT id, name FROM contacts ORDER BY id",
                   "full_name": "SELECT id, full_name FROM contacts ORDER BY id"}
        with closing(sqlite3.connect(path or self.path)) as consumer:
            return consumer.execute(queries[column]).fetchall()

    def legacy_write(self, name):
        with closing(sqlite3.connect(self.path)) as writer:
            writer.execute("UPDATE contacts SET name = ? WHERE id = 1", (name,))
            writer.commit()

    def expand(self):
        self.database.execute("ALTER TABLE contacts ADD COLUMN full_name TEXT")
        self.database.commit()

    def test_old_writer_can_invalidate_application_only_dual_writes(self):
        self.expand()
        self.database.execute("UPDATE contacts SET full_name = name")
        self.database.commit()
        self.legacy_write("Grace")
        self.assertEqual(self.consume("name"), [(1, "Grace"), (2, "Turing")])
        self.assertEqual(self.consume("full_name"), [(1, "Ada"), (2, "Turing")])

    def test_mixed_writers_cutover_contract_and_recovery(self):
        self.database.executemany("INSERT INTO contacts VALUES (?, ?)", [(3, "Edsger"), (4, "Barbara")])
        self.database.commit()
        self.expand()
        # During compatibility, name remains authoritative for old writers.
        self.database.executescript("""
            CREATE TRIGGER contacts_insert AFTER INSERT ON contacts BEGIN
                UPDATE contacts SET full_name = NEW.name WHERE id = NEW.id;
            END;
            CREATE TRIGGER contacts_update AFTER UPDATE OF name ON contacts BEGIN
                UPDATE contacts SET full_name = NEW.name WHERE id = NEW.id;
            END;
        """)
        self.legacy_write("Grace")
        self.database.execute("UPDATE contacts SET name = ?, full_name = ? WHERE id = 2", ("Alan", "Alan"))
        self.database.commit()
        self.assertIn((3, None), self.consume("full_name"))
        # Bounded batches do real work and preserve synchronized live values.
        for _ in range(2):
            batch = self.database.execute("""
                UPDATE contacts SET full_name = name WHERE id IN (
                    SELECT id FROM contacts WHERE full_name IS NULL ORDER BY id LIMIT 1
                )
            """)
            self.assertEqual(batch.rowcount, 1)
            self.database.commit()
        with closing(sqlite3.connect(self.path)) as old_writer:
            old_writer.execute("INSERT INTO contacts (id, name) VALUES (?, ?)", (5, "Lin"))
            old_writer.commit()
        expected = [(1, "Grace"), (2, "Alan"), (3, "Edsger"), (4, "Barbara"), (5, "Lin")]
        self.assertEqual(self.consume("full_name"), expected)
        self.assertEqual(self.consume("name"), expected)
        self.legacy_write("Hopper")
        expected = [(1, "Hopper"), (2, "Alan"), (3, "Edsger"), (4, "Barbara"), (5, "Lin")]
        self.assertEqual(self.consume("full_name"), expected)
        # Old reads remain usable through cutover and application rollback.
        self.assertEqual(self.consume("name"), expected)
        recovery = self.root / "recovery.db"
        with closing(sqlite3.connect(recovery)) as backup:
            self.database.backup(backup)
        # Contract only after this fixture's old consumers have stopped.
        self.database.executescript("""
            BEGIN;
            CREATE TABLE contacts_next (id INTEGER PRIMARY KEY, full_name TEXT NOT NULL);
            INSERT INTO contacts_next SELECT id, full_name FROM contacts;
            DROP TABLE contacts;
            ALTER TABLE contacts_next RENAME TO contacts;
            COMMIT;
        """)
        self.assertEqual(self.consume("full_name"), expected)
        with self.assertRaisesRegex(sqlite3.OperationalError, "no such column"):
            self.consume("name")
        # Recovery comes from the backup, not from reverting application code.
        self.assertEqual(self.consume("name", recovery), expected)


if __name__ == "__main__":
    unittest.main()
