#!/usr/bin/env python3
"""Exercise the secret-scanning process boundary and optional real Gitleaks scans."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

PROJECT_ROOT = Path(__file__).resolve().parents[1]
RUNNER = PROJECT_ROOT / "skills/security-best-practices/scripts/scan-secrets.py"
REAL_GITLEAKS = os.environ.get("GITLEAKS_BIN") or shutil.which("gitleaks")


class ScannerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="grimoire-secret-scan-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.target = self.root / "target"
        self.target.mkdir()
        self.secret = "fixture-sensitive-value-do-not-echo"
        self.scanner = self.root / "fake-gitleaks"
        self.scanner.write_text(
            f"#!{sys.executable}\n"
            "import json,os,sys\n"
            "from pathlib import Path\n"
            "if sys.argv[1:] == ['version']:\n"
            " print('8.30.1'); sys.exit(0)\n"
            "Path(os.environ['SCAN_CALL']).write_text(json.dumps(sys.argv[1:]))\n"
            "print(os.environ['SCAN_STDOUT'])\n"
            "print(os.environ.get('SCAN_STDERR',''),file=sys.stderr)\n"
            "sys.exit(int(os.environ['SCAN_EXIT']))\n"
        )
        self.scanner.chmod(0o755)
        self.finding = {
            "File": "src/auth.php", "RuleID": "fixture-token", "StartLine": 4,
            "EndLine": 4, "Secret": self.secret, "Match": self.secret,
            "Line": "token=" + self.secret, "Description": self.secret,
            "Commit": "a" * 40, "FutureField": self.secret,
        }

    def invoke(self, *, payload=None, raw=None, code=0, stderr="", extra=(), binary=None):
        env = os.environ.copy()
        for key in ("GITLEAKS_CONFIG", "GITLEAKS_CONFIG_TOML"):
            env.pop(key, None)
        env.update(SCAN_STDOUT=raw if raw is not None else json.dumps([] if payload is None else payload),
                   SCAN_EXIT=str(code), SCAN_STDERR=stderr,
                   SCAN_CALL=str(self.root / "call.json"))
        completed = subprocess.run(
            [sys.executable, str(RUNNER), "--gitleaks", str(binary or self.scanner),
             "--mode", "dir", "--target", str(self.target), *extra],
            env=env, capture_output=True, text=True, check=False,
        )
        self.assertNotIn(self.secret, completed.stdout + completed.stderr)
        return completed.returncode, json.loads(completed.stdout)

    def test_only_location_metadata_crosses_process_boundary(self):
        code, result = self.invoke(payload=[self.finding], code=10, stderr=self.secret)
        self.assertEqual(code, 1)
        self.assertEqual(result["status"], "findings")
        self.assertEqual(result["findings"], [{"file": "src/auth.php", "rule_id": "fixture-token",
                          "start_line": 4, "end_line": 4, "commit": "a" * 40}])

    def test_no_findings_and_warnings_are_distinct_from_unavailable_scanner(self):
        code, result = self.invoke(stderr="WRN some files were skipped")
        self.assertEqual((code, result["status"]), (0, "no_findings"))
        self.assertTrue(result["coverage"]["scanner_warnings"])
        code, result = self.invoke(binary=self.root / "missing-gitleaks")
        self.assertEqual((code, result["status"]), (2, "unavailable"))

    def test_failure_or_inconsistent_report_is_not_a_clean_scan(self):
        cases = [(1, [], self.secret), (10, [], ""), (0, [self.finding], ""),
                 (0, {"error": self.secret}, ""), (10, [{"Secret": self.secret}], "")]
        for code, payload, stderr in cases:
            with self.subTest(scanner_exit=code, payload_type=type(payload).__name__):
                status, result = self.invoke(payload=payload, code=code, stderr=stderr)
                self.assertEqual((status, result["status"]), (2, "error"))

    def test_bad_config_does_not_echo_inline_credentials_in_diagnostics(self):
        code, result = self.invoke(code=126, stderr="bad config: " + self.secret)
        self.assertEqual((code, result["status"]), (2, "error"))

    def test_malformed_report_does_not_echo_its_contents(self):
        code, result = self.invoke(raw='[{"Secret":"' + self.secret)
        self.assertEqual((code, result["status"]), (2, "error"))

    def test_explicit_config_and_baseline_are_preserved_and_recorded(self):
        config = self.root / "rules.toml"
        config.write_text('[extend]\nuseDefault = true\n')
        baseline = self.root / "baseline.json"
        baseline.write_text("[]")
        ignore = self.target / ".gitleaksignore"
        ignore.write_text("some-fingerprint\n")
        before = {p: p.read_bytes() for p in [config, baseline, ignore]}
        code, result = self.invoke(extra=["--config", str(config), "--baseline", str(baseline)])
        self.assertEqual(code, 0)
        self.assertEqual(result["config"]["path"], str(config))
        self.assertEqual(result["baseline"]["path"], str(baseline))
        self.assertEqual(result["coverage"]["ignore_file"]["path"], str(ignore))
        self.assertEqual(before, {p: p.read_bytes() for p in before})
        command = json.loads((self.root / "call.json").read_text())
        self.assertEqual(command[:2], ["dir", str(self.target)])
        self.assertIn("--redact=100", command)
        self.assertIn("--report-path=-", command)
        self.assertNotIn("--verbose", command)

    def test_invalid_baseline_and_history_options_do_not_start_scan(self):
        baseline = self.root / "baseline.json"
        baseline.write_text('{"Secret":"' + self.secret + '"}')
        for extra in [["--baseline", str(baseline)], ["--revision", "HEAD"]]:
            with self.subTest(options=extra):
                code, result = self.invoke(extra=extra)
                self.assertEqual((code, result["status"]), (2, "error"))
                self.assertFalse((self.root / "call.json").exists())


@unittest.skipUnless(REAL_GITLEAKS, "Gitleaks not installed; set GITLEAKS_BIN for real integration checks")
class RealScannerTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="grimoire-gitleaks-real-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        self.token = "ghp_" + "aB3dE5fG7hI9jK1mN3pQ5rS7tU9vW1xY3zA5"
        self.git("init", "-q")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")

    def git(self, *args):
        return subprocess.run(["git", "-C", str(self.repo), *args], check=True,
                              capture_output=True, text=True).stdout.strip()

    def invoke(self, mode, target=None, extra=()):
        env = os.environ.copy()
        env.pop("GITLEAKS_CONFIG", None)
        env.pop("GITLEAKS_CONFIG_TOML", None)
        result = subprocess.run([sys.executable, str(RUNNER), "--gitleaks", REAL_GITLEAKS,
                                 "--mode", mode, "--target", str(target or self.repo), *extra],
                                env=env, capture_output=True, text=True, check=False)
        self.assertNotIn(self.token, result.stdout + result.stderr)
        return result.returncode, json.loads(result.stdout)

    def test_working_tree_and_git_history_have_separate_scopes(self):
        secret = self.repo / "settings.env"
        secret.write_text("GITHUB_TOKEN=" + self.token + "\n")
        self.git("add", ".")
        self.git("commit", "-qm", "fixture credential")
        first = self.git("rev-parse", "HEAD")
        secret.write_text("GITHUB_TOKEN=${GITHUB_TOKEN}\n")
        self.git("add", ".")
        self.git("commit", "-qm", "replace fixture value")
        code, result = self.invoke("dir")
        self.assertEqual((code, result["status"]), (0, "no_findings"))
        code, result = self.invoke("git")
        self.assertEqual((code, result["status"]), (1, "findings"))
        self.assertTrue(any(f.get("commit") == first for f in result["findings"]))
        code, result = self.invoke("git", extra=["--revision", first + "^!"])
        self.assertEqual(code, 1)
        self.assertEqual({f["commit"] for f in result["findings"]}, {first})

    def test_scope_does_not_expand_from_subtree_and_false_positive_can_be_triaged(self):
        subtree = self.repo / "src"
        subtree.mkdir()
        (subtree / "placeholder.env").write_text("GITHUB_TOKEN=<YOUR_API_KEY>\n")
        (self.repo / "outside.env").write_text("GITHUB_TOKEN=" + self.token + "\n")
        (subtree / "symlink.env").symlink_to(self.repo / "outside.env")
        code, result = self.invoke("dir", target=subtree)
        self.assertEqual((code, result["status"]), (0, "no_findings"))
        code, result = self.invoke("git", target=subtree)
        self.assertEqual((code, result["status"]), (2, "error"))
        code, result = self.invoke("dir")
        self.assertEqual((code, result["status"]), (1, "findings"))
        self.assertTrue(any(f["rule_id"] == "github-pat" for f in result["findings"]))

    def test_invalid_config_reports_failure_without_printing_its_contents(self):
        config = self.repo / ".gitleaks.toml"
        config.write_text('bad = "' + self.token + '\n')
        code, result = self.invoke("dir")
        self.assertEqual((code, result["status"]), (2, "error"))

    def test_existing_baseline_suppression_is_recorded_without_modifying_it(self):
        source = self.repo / "settings.env"
        source.write_text("GITHUB_TOKEN=" + self.token + "\n")
        env = os.environ.copy()
        env.pop("GITLEAKS_CONFIG", None)
        env.pop("GITLEAKS_CONFIG_TOML", None)
        raw = subprocess.run([REAL_GITLEAKS, "dir", str(self.repo), "--redact=100",
                              "--no-banner", "--report-format=json", "--report-path=-"],
                             cwd=self.repo, env=env, capture_output=True, text=True, check=False)
        self.assertEqual(raw.returncode, 1)
        self.assertNotIn(self.token, raw.stdout + raw.stderr)
        baseline = self.root / "reviewed-baseline.json"
        baseline.write_text(raw.stdout)
        before = baseline.read_bytes()
        code, result = self.invoke("dir", extra=["--baseline", str(baseline)])
        self.assertEqual((code, result["status"]), (0, "no_findings"))
        self.assertEqual(result["baseline"]["path"], str(baseline))
        self.assertEqual(baseline.read_bytes(), before)
        self.assertEqual(source.read_text(), "GITHUB_TOKEN=" + self.token + "\n")


if __name__ == "__main__":
    unittest.main()
