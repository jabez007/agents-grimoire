#!/usr/bin/env python3
"""Merge the repository's per-prompt hook into a client's hook settings, preserving other hooks.

Claude Code's settings.json and Codex's hooks.json share this format. The hook
prints the unslop skill, then each reminder file, on every prompt. With
--antigravity, it writes a named PreInvocation hook into Antigravity's hooks.json
instead, which injects the same files once per turn.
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
# Antigravity's hooks.json keys each hook by name, so setup owns this one name.
ANTIGRAVITY_HOOK = "agents-grimoire-unslop"
ANTIGRAVITY_RUNNER = Path(__file__).resolve().with_name("antigravity-prompt-hook.py")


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
    # Check every event, not only ours: a file with a broken entry is the
    # user's to fix, and rewriting it would hide the problem.
    for event, event_groups in hooks.items():
        if not isinstance(event_groups, list):
            raise ValueError(f"hooks.{event} must be an array")
        for group in event_groups:
            if not isinstance(group, dict) or not isinstance(group.get("hooks"), list):
                raise ValueError(f"each {event} group must contain a hooks array")
            if not all(isinstance(hook, dict) for hook in group["hooks"]):
                raise ValueError("each hook must be an object")
    groups = hooks.setdefault("UserPromptSubmit", [])

    updated = []
    for group in groups:
        remaining = [hook for hook in group["hooks"] if not is_managed(hook)]
        if remaining or not group["hooks"]:
            updated.append({**group, "hooks": remaining})
    updated.append({"hooks": [{"type": "command", "command": command, "timeout": 5}]})
    hooks["UserPromptSubmit"] = updated


def merge_antigravity_hook(settings, command):
    """Point the managed named hook at command, leaving every other named hook alone."""
    settings[ANTIGRAVITY_HOOK] = {
        "PreInvocation": [{"type": "command", "command": command, "timeout": 5}]
    }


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


def install(settings_path, prompt_paths, antigravity=False):
    """Write one managed hook that supplies every file in prompt_paths, in order."""
    # Update a linked settings file's target, preserving the user's symlink.
    settings_path = settings_path.resolve()
    prompt_paths = [path.resolve(strict=True) for path in prompt_paths]
    original, settings = read_settings(settings_path)
    if antigravity:
        command = shlex.join(
            [sys.executable, str(ANTIGRAVITY_RUNNER), *map(str, prompt_paths)]
        )
        merge_antigravity_hook(settings, command)
    else:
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
        arguments = sys.argv[1:]
        antigravity = arguments[:1] == ["--antigravity"]
        arguments = arguments[antigravity:]
        if len(arguments) < 2:
            raise ValueError(
                "usage: install-prompt-hook.py [--antigravity] SETTINGS SKILL [REMINDER...]"
            )
        install(Path(arguments[0]), [Path(argument) for argument in arguments[1:]], antigravity)
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot configure prompt hook: {error}")
