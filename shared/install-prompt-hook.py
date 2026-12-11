#!/usr/bin/env python3
"""Merge the repository's per-prompt hook into a client's hook settings, preserving other hooks.

Claude Code's settings.json and Codex's hooks.json share this format. The hook
prints the unslop skill, then each reminder file, on every prompt.
"""

import json
import os
from pathlib import Path
import shlex
import shutil
import sys
import tempfile

# Installed settings on every machine carry this suffix, so it keeps the name
# it had when the hook printed only unslop. Renaming it would orphan those hooks.
MARKER = " # agents-grimoire: unslop"


def read_settings(settings_path):
    """Return the settings file's original bytes (None if absent) and its parsed object."""
    original = settings_path.read_bytes() if settings_path.exists() else None
    settings = json.loads(original) if original and original.strip() else {}
    if not isinstance(settings, dict):
        raise ValueError("hook settings must be a JSON object")
    return original, settings


def is_managed(hook):
    """Return whether setup owns this hook, judged by the marker suffix on its command."""
    command = hook.get("command", "")
    return (
        hook.get("type") == "command"
        and isinstance(command, str)
        and command.endswith(MARKER)
    )


def merge_prompt_hook(settings, command):
    """Replace every managed UserPromptSubmit hook in settings with one running command.

    Other hooks keep their groups and order. A group left empty by the removal is
    dropped, and the managed hook goes last in a group of its own.
    """
    hooks = settings.setdefault("hooks", {})
    if not isinstance(hooks, dict):
        raise ValueError("settings.hooks must be an object")
    groups = hooks.setdefault("UserPromptSubmit", [])
    if not isinstance(groups, list):
        raise ValueError("hooks.UserPromptSubmit must be an array")

    updated = []
    for group in groups:
        if not isinstance(group, dict) or not isinstance(group.get("hooks"), list):
            raise ValueError("each UserPromptSubmit group must contain a hooks array")
        if not all(isinstance(hook, dict) for hook in group["hooks"]):
            raise ValueError("each hook must be an object")
        remaining = [hook for hook in group["hooks"] if not is_managed(hook)]
        if remaining or not group["hooks"]:
            updated.append({**group, "hooks": remaining})
    updated.append({"hooks": [{"type": "command", "command": command, "timeout": 5}]})
    hooks["UserPromptSubmit"] = updated


def write_settings(settings_path, original, settings):
    """Back up the original settings, then replace the file atomically with its mode kept."""
    rendered = (json.dumps(settings, indent=2, ensure_ascii=False) + "\n").encode()
    settings_path.parent.mkdir(parents=True, exist_ok=True)
    if original is not None:
        descriptor, backup = tempfile.mkstemp(
            prefix=settings_path.name + ".before-prompt-hook-",
            dir=settings_path.parent,
        )
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(original)
        print(f"  Backed up hook settings: {backup}")
    descriptor, temporary = tempfile.mkstemp(
        prefix="." + settings_path.name + ".", dir=settings_path.parent
    )
    try:
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(rendered)
        if original is not None:
            shutil.copymode(settings_path, temporary)
        os.replace(temporary, settings_path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def install(settings_path, prompt_paths):
    """Write one managed UserPromptSubmit hook that prints every file in prompt_paths, in order."""
    # Update a linked settings file's target, preserving the user's symlink.
    settings_path = settings_path.resolve()
    prompt_paths = [path.resolve(strict=True) for path in prompt_paths]
    original, settings = read_settings(settings_path)
    command = (
        "cat " + " ".join(shlex.quote(str(path)) for path in prompt_paths) + MARKER
    )
    merge_prompt_hook(settings, command)
    if original and original.strip() and json.loads(original) == settings:
        print(f"  Prompt hook already configured: {settings_path}")
        return
    write_settings(settings_path, original, settings)
    print(f"  Configured per-prompt hook: {settings_path}")


if __name__ == "__main__":
    try:
        if len(sys.argv) < 3:
            raise ValueError(
                "usage: install-prompt-hook.py SETTINGS SKILL [REMINDER...]"
            )
        install(Path(sys.argv[1]), [Path(argument) for argument in sys.argv[2:]])
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot configure prompt hook: {error}")
