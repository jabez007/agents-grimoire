#!/usr/bin/env python3
"""Install the pinned Gitleaks release into a user-selected binary directory."""

import hashlib
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

VERSION = "8.30.1"
# Official release digests from the v8.30.1 assets and checksums manifest:
# https://github.com/gitleaks/gitleaks/releases/tag/v8.30.1
CHECKSUMS = {
    "darwin_arm64": "b40ab0ae55c505963e365f271a8d3846efbc170aa17f2607f13df610a9aeb6a5",
    "darwin_x64": "dfe101a4db2255fc85120ac7f3d25e4342c3c20cf749f2c20a18081af1952709",
    "linux_arm64": "e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080",
    "linux_x64": "551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb",
}


def release_asset():
    system, machine = platform.system().lower(), platform.machine().lower()
    arch = {"x86_64": "x64", "amd64": "x64", "aarch64": "arm64", "arm64": "arm64"}.get(machine)
    key = f"{system}_{arch}"
    if key not in CHECKSUMS:
        raise ValueError(f"Unsupported Gitleaks install platform: {system}/{machine}. Install it separately.")
    return f"gitleaks_{VERSION}_{key}.tar.gz", CHECKSUMS[key]


def has_pinned_version(binary):
    try:
        result = subprocess.run([str(binary), "version"], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        return False
    return result.returncode == 0 and result.stdout.strip() == VERSION


def install(bin_dir):
    asset, checksum = release_asset()
    target = bin_dir / "gitleaks"
    if has_pinned_version(target):
        print(f"  Gitleaks {VERSION} already installed: {target}")
        return

    url = f"https://github.com/gitleaks/gitleaks/releases/download/v{VERSION}/{asset}"
    with tempfile.TemporaryDirectory(prefix="grimoire-gitleaks-") as temporary:
        archive = Path(temporary) / asset
        digest = hashlib.sha256()
        with urllib.request.urlopen(url, timeout=45) as response, archive.open("wb") as output:
            while chunk := response.read(1024 * 1024):
                digest.update(chunk)
                output.write(chunk)
        if digest.hexdigest() != checksum:
            raise ValueError("Gitleaks archive checksum mismatch; existing executable was preserved.")

        with tarfile.open(archive, "r:gz") as package:
            members = [member for member in package.getmembers() if member.name == "gitleaks"]
            if len(members) != 1 or not members[0].isfile():
                raise ValueError("Gitleaks archive must contain one regular gitleaks executable.")
            # Copy only the named executable. Never extract archive paths or links.
            bin_dir.mkdir(parents=True, exist_ok=True)
            descriptor, staged_path = tempfile.mkstemp(prefix=".gitleaks-", dir=bin_dir)
            staged = Path(staged_path)
            try:
                with os.fdopen(descriptor, "wb") as output, package.extractfile(members[0]) as source:
                    shutil.copyfileobj(source, output)
                staged.chmod(0o755)
                if not has_pinned_version(staged):
                    raise ValueError("Downloaded Gitleaks failed version verification; existing executable was preserved.")
                os.replace(staged, target)
            finally:
                staged.unlink(missing_ok=True)
    print(f"  Installed Gitleaks {VERSION}: {target}")


if __name__ == "__main__":
    try:
        if len(sys.argv) != 2:
            raise ValueError("Usage: install-gitleaks.py BIN_DIRECTORY")
        install(Path(sys.argv[1]).expanduser())
    except (OSError, ValueError, tarfile.TarError) as error:
        sys.exit(f"Cannot install Gitleaks: {error}")
