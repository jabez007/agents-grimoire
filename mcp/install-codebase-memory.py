#!/usr/bin/env python3
"""Install a pinned codebase-memory binary or register its stdio MCP command."""

import argparse
import hashlib
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request

from client_config import local_server, register_server


VERSION = "0.12.1"
RELEASE_URL = f"https://github.com/DeusData/codebase-memory-mcp/releases/download/v{VERSION}"
# Official release archive digests from the immutable v0.12.1 assets:
# https://github.com/DeusData/codebase-memory-mcp/releases/tag/v0.12.1
CHECKSUMS = {
    "darwin-amd64": "ca6e64397a8ae80cec898a8205a6aa16750ac798acc05a0c3ed983837944a581",
    "darwin-arm64": "9bfcbe38414b47969a3e1d1c1999f5357409387c86fa3d24221b5458267660d2",
    "linux-amd64-portable": "8c3d0341064301e78ecc84cf7348d4e2c6562a0f57448243ea560aaa34de36c1",
    "linux-arm64-portable": "ed0f1f548cd79b121c401c2e9f7841c189a001af26d3768368088c24f6a53533",
}


def release_asset():
    system, machine = platform.system().lower(), platform.machine().lower()
    arch = {"x86_64": "amd64", "amd64": "amd64", "aarch64": "arm64", "arm64": "arm64"}.get(machine)
    key = f"{system}-{arch}" + ("-portable" if system == "linux" else "")
    if key not in CHECKSUMS:
        raise ValueError(f"Unsupported codebase-memory install platform: {system}/{machine}. Install it separately.")
    return f"codebase-memory-mcp-{key}.tar.gz", CHECKSUMS[key]


def has_pinned_version(executable):
    try:
        result = subprocess.run([str(executable), "--version"], capture_output=True, text=True, timeout=10)
    except (OSError, subprocess.SubprocessError):
        return False
    return result.returncode == 0 and re.fullmatch(
        rf"codebase-memory-mcp v?{re.escape(VERSION)}", result.stdout.strip()
    ) is not None


def install_runtime(bin_dir):
    asset, checksum = release_asset()
    bin_dir = bin_dir.expanduser().absolute()
    target = bin_dir / "codebase-memory-mcp"
    if has_pinned_version(target):
        print(f"  codebase-memory {VERSION} already installed: {target}")
        return

    print(f"Installing codebase-memory {VERSION} (explicitly requested)...", flush=True)
    with tempfile.TemporaryDirectory(prefix="grimoire-codebase-memory-") as temporary:
        archive = Path(temporary) / asset
        digest = hashlib.sha256()
        with urllib.request.urlopen(f"{RELEASE_URL}/{asset}", timeout=45) as response, archive.open("wb") as output:
            while chunk := response.read(1024 * 1024):
                digest.update(chunk)
                output.write(chunk)
        if digest.hexdigest() != checksum:
            raise ValueError("codebase-memory archive checksum mismatch; existing executable was preserved")
        with tarfile.open(archive, "r:gz") as package:
            members = [member for member in package.getmembers() if member.name == "codebase-memory-mcp"]
            if len(members) != 1 or not members[0].isfile():
                raise ValueError("archive must contain one regular codebase-memory-mcp executable")
            bin_dir.mkdir(parents=True, exist_ok=True)
            descriptor, staged_path = tempfile.mkstemp(prefix=".codebase-memory-", dir=bin_dir)
            staged = Path(staged_path)
            try:
                # Copy only this regular file, never archive paths or links.
                with os.fdopen(descriptor, "wb") as output, package.extractfile(members[0]) as source:
                    shutil.copyfileobj(source, output)
                staged.chmod(0o755)
                if platform.system() == "Darwin":
                    # Match upstream's ad-hoc signing before verifying execution.
                    subprocess.run(["codesign", "--sign", "-", "--force", str(staged)],
                                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
                if not has_pinned_version(staged):
                    raise ValueError(f"codebase-memory failed version verification for {VERSION}; existing executable was preserved")
                os.replace(staged, target)
            finally:
                staged.unlink(missing_ok=True)
    print(f"  Installed codebase-memory {VERSION}: {target}")


def install(cli, executable):
    entry = local_server(cli, Path(executable).absolute())
    register_server(cli, "codebase-memory", entry, "codebase-memory")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_mutually_exclusive_group()
    actions.add_argument("--install", type=Path, metavar="BIN_DIRECTORY")
    actions.add_argument("--check", type=Path, metavar="EXECUTABLE")
    parser.add_argument("client", nargs="?", choices=("claude", "codex", "gemini", "antigravity", "opencode", "pi"))
    parser.add_argument("executable", nargs="?", type=Path)
    args = parser.parse_args()
    if (args.install or args.check) and (args.client or args.executable):
        parser.error("installation and version checks cannot be combined with registration")
    if args.install:
        install_runtime(args.install)
    elif args.check:
        if not has_pinned_version(args.check):
            raise ValueError(f"requires codebase-memory-mcp {VERSION}; install it with --install-codebase-memory")
    elif args.client and args.executable:
        install(args.client, args.executable)
    else:
        parser.error("specify --install BIN_DIRECTORY, --check EXECUTABLE, or CLIENT EXECUTABLE")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.SubprocessError, tarfile.TarError) as error:
        sys.exit(f"Cannot set up codebase-memory: {error}")
