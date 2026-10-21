#!/usr/bin/env python3
"""Exercise the opt-in Gitleaks installer without downloading release assets."""

import hashlib
from contextlib import ExitStack
import importlib.util
import io
from pathlib import Path
import subprocess
import tarfile
import tempfile
import unittest
from unittest.mock import patch
import urllib.error

ROOT = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location("install_gitleaks", ROOT / "security/install-gitleaks.py")
INSTALLER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(INSTALLER)


class SecurityToolTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="grimoire-security-tools-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.bin_dir = self.root / "home/.local/bin"
        self.target = self.bin_dir / "gitleaks"
        self.patches = ExitStack()
        self.addCleanup(self.patches.close)
        self.output = self.patches.enter_context(patch("sys.stdout", new_callable=io.StringIO))
        self.patches.enter_context(patch.object(INSTALLER.platform, "system", return_value="Linux"))
        self.patches.enter_context(patch.object(INSTALLER.platform, "machine", return_value="x86_64"))

    def archive(self, *, version=None, exit_code=0, member_name="gitleaks", member_type=tarfile.REGTYPE):
        version = version or INSTALLER.VERSION
        script = f"#!/bin/sh\nprintf '%s\\n' '{version}'\nexit {exit_code}\n".encode()
        output = io.BytesIO()
        with tarfile.open(fileobj=output, mode="w:gz") as archive:
            member = tarfile.TarInfo(member_name)
            member.type = member_type
            member.linkname = "elsewhere"
            member.size = len(script) if member_type == tarfile.REGTYPE else 0
            archive.addfile(member, io.BytesIO(script) if member.size else None)
        payload = output.getvalue()
        checksum = hashlib.sha256(payload).hexdigest()
        return payload, checksum

    def download(self, payload, checksum):
        self.patches.enter_context(patch.object(INSTALLER, "CHECKSUMS", {"linux_x64": checksum}))
        return self.patches.enter_context(patch.object(INSTALLER.urllib.request, "urlopen", return_value=io.BytesIO(payload)))

    def old_executable(self):
        self.bin_dir.mkdir(parents=True)
        self.target.write_text("#!/bin/sh\necho 8.0.0\n")
        self.target.chmod(0o755)
        return self.target.read_bytes()

    def test_install_upgrade_and_repeat_without_downloading(self):
        self.old_executable()
        payload, checksum = self.archive()
        request = self.download(payload, checksum)
        INSTALLER.install(self.bin_dir)
        self.assertTrue(INSTALLER.has_pinned_version(self.target))
        self.assertIn(f"/v{INSTALLER.VERSION}/gitleaks_{INSTALLER.VERSION}_linux_x64.tar.gz",
                      request.call_args.args[0])
        installed = self.target.read_bytes()
        INSTALLER.install(self.bin_dir)
        self.assertEqual(request.call_count, 1)
        self.assertEqual(self.target.read_bytes(), installed)
        self.assertEqual(list(self.bin_dir.glob(".gitleaks-*")), [])

    def test_fresh_install_creates_executable_directory(self):
        payload, checksum = self.archive()
        self.download(payload, checksum)
        INSTALLER.install(self.bin_dir)
        self.assertTrue(INSTALLER.has_pinned_version(self.target))
        self.assertIn("Installed Gitleaks", self.output.getvalue())

    def test_failed_download_preserves_existing_executable(self):
        original = self.old_executable()
        with patch.object(INSTALLER.urllib.request, "urlopen", side_effect=urllib.error.URLError("offline")):
            with self.assertRaises(OSError):
                INSTALLER.install(self.bin_dir)
        self.assertEqual(self.target.read_bytes(), original)

    def test_checksum_failure_never_executes_download(self):
        original = self.old_executable()
        payload, _ = self.archive()
        self.download(payload, "0" * 64)
        with patch.object(INSTALLER.subprocess, "run", wraps=subprocess.run) as run:
            with self.assertRaisesRegex(ValueError, "checksum mismatch"):
                INSTALLER.install(self.bin_dir)
            self.assertEqual(run.call_count, 1)  # Only the existing executable's version.
        self.assertEqual(self.target.read_bytes(), original)

    def test_bad_binary_preserves_existing_executable_and_cleans_stage(self):
        original = self.old_executable()
        for version, exit_code in [("0.0.0", 0), (INSTALLER.VERSION, 1)]:
            with self.subTest(version=version, exit_code=exit_code):
                payload, checksum = self.archive(version=version, exit_code=exit_code)
                self.download(payload, checksum)
                with self.assertRaisesRegex(ValueError, "version verification"):
                    INSTALLER.install(self.bin_dir)
                self.assertEqual(self.target.read_bytes(), original)
                self.assertEqual(list(self.bin_dir.glob(".gitleaks-*")), [])

    def test_archive_paths_and_links_are_not_extracted(self):
        for name, kind in [("../gitleaks", tarfile.REGTYPE), ("gitleaks", tarfile.SYMTYPE)]:
            with self.subTest(name=name, kind=kind):
                payload, checksum = self.archive(member_name=name, member_type=kind)
                self.download(payload, checksum)
                with self.assertRaisesRegex(ValueError, "regular gitleaks executable"):
                    INSTALLER.install(self.bin_dir)
                self.assertFalse(self.target.exists())
        self.assertFalse((self.root / "home/.local/gitleaks").exists())

    def test_supported_platforms_and_unsupported_platform_failure(self):
        with patch.object(INSTALLER.urllib.request, "urlopen") as request:
            for system in ["Linux", "Darwin"]:
                for machine in ["x86_64", "amd64", "arm64", "aarch64"]:
                    with patch.object(INSTALLER.platform, "system", return_value=system), \
                         patch.object(INSTALLER.platform, "machine", return_value=machine):
                        name, checksum = INSTALLER.release_asset()
                        self.assertIn(system.lower(), name)
                        self.assertEqual(len(checksum), 64)
            with patch.object(INSTALLER.platform, "system", return_value="Windows"):
                with self.assertRaisesRegex(ValueError, "Unsupported"):
                    INSTALLER.install(self.bin_dir)
            request.assert_not_called()


if __name__ == "__main__":
    unittest.main()
