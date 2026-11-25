"""Build a checksum-pinned MemPalace wheel with the temporary Codex parser fix."""

import argparse
import ast
import base64
import csv
import hashlib
import io
import json
import os
from pathlib import Path
import tempfile
import urllib.request
import zipfile

BASE_VERSION = "3.12.0"
VERSION = "3.12.0+grimoire.1"
BASE_SHA256 = "3832534f377f3a81a324f741f90bf3c1ec277d49404608257cde1b5b0d52626f"
BASE_URL = "https://files.pythonhosted.org/packages/"
UPSTREAM_PR = "https://github.com/MemPalace/mempalace/pull/2233"
UPSTREAM_REVISION = "87c0f2a7dd51045b19302667932352ec9bf605ce"
FILENAME = f"mempalace-{VERSION}-py3-none-any.whl"


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError(
            "Unexpected upstream package layout; refusing to build the backport"
        )
    return text.replace(old, new, 1)


def patch_normalizer(source):
    """Put the backport in front of upstream's Codex parser, keeping both.

    Upstream's parser is renamed, not removed, so rollouts in formats only
    upstream reads, such as response_item-only sessions, still parse.
    """
    tree = ast.parse(source)
    node = next(
        item
        for item in tree.body
        if isinstance(item, ast.FunctionDef) and item.name == "_try_codex_jsonl"
    )
    lines = source.splitlines(keepends=True)
    header = node.lineno - 1
    lines[header] = replace_once(
        lines[header], "def _try_codex_jsonl(", "def _upstream_try_codex_jsonl("
    )
    wrapper = '''

def _try_codex_jsonl(content: str) -> Optional[str]:
    """Read item_completed events with the local backport, else upstream's parser."""
    from ._grimoire_codex import codex_messages

    messages = codex_messages(content)
    if messages:
        return _messages_to_transcript(messages)
    return _upstream_try_codex_jsonl(content)
'''
    return (
        "".join(lines[: node.end_lineno]) + wrapper + "".join(lines[node.end_lineno :])
    )


def wheel_files(base):
    """Reject every base artifact except the pinned official wheel."""
    if hashlib.sha256(base).hexdigest() != BASE_SHA256:
        raise ValueError("MemPalace base wheel checksum mismatch")
    with zipfile.ZipFile(io.BytesIO(base)) as archive:
        files = {
            name: archive.read(name)
            for name in archive.namelist()
            if not name.endswith("/")
        }
    old = f"mempalace-{BASE_VERSION}.dist-info/"
    new = f"mempalace-{VERSION}.dist-info/"
    files = {
        new + name[len(old) :] if name.startswith(old) else name: data
        for name, data in files.items()
    }
    files["mempalace/normalize.py"] = patch_normalizer(
        files["mempalace/normalize.py"].decode()
    ).encode()
    files["mempalace/_grimoire_codex.py"] = (
        Path(__file__).with_name("mempalace_codex.py").read_bytes()
    )
    files["mempalace/version.py"] = replace_once(
        files["mempalace/version.py"].decode(),
        f'__version__ = "{BASE_VERSION}"',
        f'__version__ = "{VERSION}"',
    ).encode()
    files[new + "METADATA"] = replace_once(
        files[new + "METADATA"].decode(),
        f"\nVersion: {BASE_VERSION}\n",
        f"\nVersion: {VERSION}\n",
    ).encode()
    files[new + "grimoire-backport.json"] = (
        json.dumps(
            {
                "base_version": BASE_VERSION,
                "base_sha256": BASE_SHA256,
                "version": VERSION,
                "upstream_pr": UPSTREAM_PR,
                "upstream_revision": UPSTREAM_REVISION,
                "scope": "conversation normalization; grimoire hooks invoke the conversation miner",
            },
            sort_keys=True,
        )
        + "\n"
    ).encode()
    files.pop(new + "RECORD")
    record = io.StringIO(newline="")
    writer = csv.writer(record, lineterminator="\n")
    for name, data in sorted(files.items()):
        digest = (
            base64.urlsafe_b64encode(hashlib.sha256(data).digest()).decode().rstrip("=")
        )
        writer.writerow([name, "sha256=" + digest, len(data)])
    writer.writerow([new + "RECORD", "", ""])
    files[new + "RECORD"] = record.getvalue().encode()
    return files


def atomic_write(path, data):
    descriptor, temporary = tempfile.mkstemp(prefix="." + path.name, dir=path.parent)
    try:
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(data)
        os.replace(temporary, path)
    finally:
        Path(temporary).unlink(missing_ok=True)


def download_base():
    """Resolve the pinned artifact through PyPI and verify its bytes before use."""
    with urllib.request.urlopen(
        f"https://pypi.org/pypi/mempalace/{BASE_VERSION}/json", timeout=30
    ) as response:
        release = json.load(response)
    artifact = next(
        item
        for item in release["urls"]
        if item["filename"] == f"mempalace-{BASE_VERSION}-py3-none-any.whl"
    )
    if artifact["digests"]["sha256"] != BASE_SHA256 or not artifact["url"].startswith(
        BASE_URL
    ):
        raise ValueError("PyPI artifact does not match the pinned MemPalace wheel")
    with urllib.request.urlopen(artifact["url"], timeout=60) as response:
        return response.read(4 * 1024 * 1024)


def build(directory, base_path=None):
    directory.mkdir(parents=True, exist_ok=True)
    cached_base = directory / f"mempalace-{BASE_VERSION}-py3-none-any.whl"
    source = base_path or cached_base
    base = source.read_bytes() if base_path or source.exists() else download_base()
    files = wheel_files(base)
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        for name, data in sorted(files.items()):
            info = zipfile.ZipInfo(name, date_time=(2026, 11, 7, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data)
    atomic_write(cached_base, base)
    target = directory / FILENAME
    atomic_write(target, buffer.getvalue())
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    parser.add_argument(
        "--output-dir", type=Path, default=cache / "agents-grimoire/mempalace"
    )
    parser.add_argument("--base-wheel", type=Path)
    args = parser.parse_args()
    print(build(args.output_dir.expanduser().absolute(), args.base_wheel))


if __name__ == "__main__":
    main()
