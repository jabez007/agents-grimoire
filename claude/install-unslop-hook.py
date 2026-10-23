#!/usr/bin/env python3
"""Merge the repository's unslop hook into Claude settings, preserving other hooks."""

import json
import os
from pathlib import Path
import shlex
import shutil
import sys
import tempfile

MARKER = " # agents-grimoire: unslop"


def install(settings_path, skill_path):
    # Update a linked settings file's target, preserving the user's symlink.
    settings_path = settings_path.resolve()
    skill_path = skill_path.resolve(strict=True)
    original = settings_path.read_bytes() if settings_path.exists() else None
    settings = json.loads(original) if original and original.strip() else {}
    if not isinstance(settings, dict):
        raise ValueError("Claude settings must be a JSON object")
    hooks = settings.setdefault("hooks", {})
    if not isinstance(hooks, dict):
        raise ValueError("settings.hooks must be an object")
    groups = hooks.setdefault("UserPromptSubmit", [])
    if not isinstance(groups, list):
        raise ValueError("hooks.UserPromptSubmit must be an array")

    command = "cat " + shlex.quote(str(skill_path)) + MARKER
    desired = {"type": "command", "command": command, "timeout": 5}
    updated = []
    for group in groups:
        if not isinstance(group, dict) or not isinstance(group.get("hooks"), list):
            raise ValueError("each UserPromptSubmit group must contain a hooks array")
        remaining = []
        for hook in group["hooks"]:
            if not isinstance(hook, dict):
                raise ValueError("each hook must be an object")
            hook_command = hook.get("command", "")
            managed = (
                hook.get("type") == "command"
                and isinstance(hook_command, str)
                and hook_command.endswith(MARKER)
            )
            if not managed:
                remaining.append(hook)
        if remaining or not group["hooks"]:
            updated.append({**group, "hooks": remaining})
    updated.append({"hooks": [desired]})
    hooks["UserPromptSubmit"] = updated
    rendered = (json.dumps(settings, indent=2, ensure_ascii=False) + "\n").encode()
    if original and original.strip() and json.loads(original) == settings:
        print(f"  Unslop hook already configured: {settings_path}")
        return

    settings_path.parent.mkdir(parents=True, exist_ok=True)
    if original is not None:
        descriptor, backup = tempfile.mkstemp(
            prefix=settings_path.name + ".before-unslop-", dir=settings_path.parent
        )
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(original)
        print(f"  Backed up Claude settings: {backup}")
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
    print(f"  Configured per-prompt unslop hook: {settings_path}")


if __name__ == "__main__":
    try:
        install(Path(sys.argv[1]), Path(sys.argv[2]))
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot configure Claude unslop hook: {error}")
