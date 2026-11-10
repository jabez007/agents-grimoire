#!/usr/bin/env python3
"""Set global Codex permission defaults, preserving unrelated configuration."""

import re
import sys
from pathlib import Path

import tomllib

# Allow direct execution by path from any working directory.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from shared.client_config import config_path, toml_value, write_config

DEFAULTS = {
    "approval_policy": "on-request",
    "approvals_reviewer": "auto_review",
    "sandbox_mode": "workspace-write",
}


def matches_config(text, expected):
    """Accept a text edit only when parsing proves it changed the intended value."""
    try:
        return tomllib.loads(text) == expected
    except tomllib.TOMLDecodeError:
        return False


def update_value(text, name, value, expected):
    """Prepend a missing root key or replace its existing assignment."""
    assignment = f"{name} = {toml_value(value)}\n"
    if matches_config(assignment + text, expected):
        return assignment + text
    lines = text.splitlines(keepends=True)
    for index, line in enumerate(lines):
        if not re.match(rf'[ \t]*(?:{name}|"{name}"|\'{name}\')[ \t]*=', line):
            continue
        # Trying complete line spans handles multiline values without treating
        # matching text inside a string or nested table as a root assignment.
        for end in range(index + 1, len(lines) + 1):
            candidate = "".join(lines[:index]) + assignment + "".join(lines[end:])
            if matches_config(candidate, expected):
                return candidate
    raise ValueError(f"cannot safely update top-level {name}; config was preserved")


def configure():
    """Apply the defaults once, following config symlinks and backing up changes."""
    path = config_path("codex").resolve()
    original = path.read_bytes() if path.exists() else None
    text = original.decode("utf-8") if original is not None else ""
    config = tomllib.loads(text)
    rendered = text
    for name, value in DEFAULTS.items():
        if config.get(name) == value:
            continue
        config = config | {name: value}
        rendered = update_value(rendered, name, value, config)
    if rendered == text:
        print(f"  Codex Approve for me already configured: {path}")
        return
    write_config(path, original, rendered.encode("utf-8"), "codex-permissions")
    print(f"  Configured Codex Approve for me: {path}")


if __name__ == "__main__":
    try:
        configure()
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot configure Codex permissions: {error}")
