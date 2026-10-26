#!/usr/bin/env python3
"""Add instruction files to OpenCode's global config, preserving other settings."""

import json
import os
from pathlib import Path
import shutil
import sys
import tempfile


def ordered_instructions(instructions, wanted):
    """Return instructions with the wanted files together, in order, where the first one was."""
    others = [entry for entry in instructions if entry not in wanted]
    positions = [index for index, entry in enumerate(instructions) if entry in wanted]
    # Entries before the first wanted one are all user entries, so its index is the split point.
    start = positions[0] if positions else len(others)
    return others[:start] + wanted + others[start:]


def install(config_path, instruction_paths):
    # Update a linked config file's target, preserving the user's symlink.
    config_path = config_path.resolve()
    wanted = [str(path.resolve(strict=True)) for path in instruction_paths]
    jsonc_path = config_path.with_suffix(".jsonc")
    if not config_path.exists() and jsonc_path.exists():
        raise ValueError(f"{jsonc_path} may contain comments, so setup leaves it alone")
    original = config_path.read_bytes() if config_path.exists() else None
    config = json.loads(original) if original and original.strip() else {
        "$schema": "https://opencode.ai/config.json"
    }
    if not isinstance(config, dict):
        raise ValueError("OpenCode config must be a JSON object")
    instructions = config.setdefault("instructions", [])
    if not isinstance(instructions, list):
        raise ValueError("instructions must be an array")
    missing = [instruction for instruction in wanted if instruction not in instructions]
    ordered = ordered_instructions(instructions, wanted)
    if ordered == instructions:
        print(f"  Instruction files already configured: {config_path}")
        return
    config["instructions"] = ordered
    rendered = (json.dumps(config, indent=2, ensure_ascii=False) + "\n").encode()

    config_path.parent.mkdir(parents=True, exist_ok=True)
    if original is not None:
        descriptor, backup = tempfile.mkstemp(
            prefix=config_path.name + ".before-instructions-", dir=config_path.parent
        )
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(original)
        print(f"  Backed up OpenCode config: {backup}")
    descriptor, temporary = tempfile.mkstemp(
        prefix="." + config_path.name + ".", dir=config_path.parent
    )
    try:
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(rendered)
        if original is not None:
            shutil.copymode(config_path, temporary)
        os.replace(temporary, config_path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
    changes = [f"Added {instruction} to OpenCode instructions" for instruction in missing]
    for change in changes or ["Reordered setup's OpenCode instructions"]:
        print(f"  {change}: {config_path}")


if __name__ == "__main__":
    try:
        if len(sys.argv) < 3:
            raise ValueError("usage: install-instructions.py CONFIG INSTRUCTION...")
        install(Path(sys.argv[1]), [Path(arg) for arg in sys.argv[2:]])
    except (OSError, ValueError) as error:
        sys.exit(f"  Cannot configure OpenCode instructions: {error}")
