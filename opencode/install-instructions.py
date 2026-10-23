#!/usr/bin/env python3
"""Add instruction files to OpenCode's global config, preserving other settings."""

import json
import os
from pathlib import Path
import shutil
import sys
import tempfile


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
    if not missing:
        print(f"  Instruction files already configured: {config_path}")
        return
    instructions.extend(missing)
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
    for instruction in missing:
        print(f"  Added {instruction} to OpenCode instructions: {config_path}")


if __name__ == "__main__":
    try:
        if len(sys.argv) < 3:
            raise ValueError("usage: install-instructions.py CONFIG INSTRUCTION...")
        install(Path(sys.argv[1]), [Path(arg) for arg in sys.argv[2:]])
    except (OSError, ValueError) as error:
        sys.exit(f"  Cannot configure OpenCode instructions: {error}")
