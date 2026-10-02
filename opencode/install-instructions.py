#!/usr/bin/env python3
"""Add an instruction file to OpenCode's global config, preserving other settings."""

import json
import os
from pathlib import Path
import shutil
import sys
import tempfile


def install(config_path, instruction_path):
    # Update a linked config file's target, preserving the user's symlink.
    config_path = config_path.resolve()
    instruction = str(instruction_path.resolve(strict=True))
    jsonc_path = config_path.with_suffix(".jsonc")
    if not config_path.exists() and jsonc_path.exists():
        raise ValueError(f"{jsonc_path} may contain comments, so setup leaves it alone")
    original = config_path.read_bytes() if config_path.exists() else None
    config = json.loads(original) if original is not None else {
        "$schema": "https://opencode.ai/config.json"
    }
    if not isinstance(config, dict):
        raise ValueError("OpenCode config must be a JSON object")
    instructions = config.setdefault("instructions", [])
    if not isinstance(instructions, list):
        raise ValueError("instructions must be an array")
    if instruction in instructions:
        print(f"  Authority policy already configured: {config_path}")
        return
    instructions.append(instruction)
    rendered = (json.dumps(config, indent=2, ensure_ascii=False) + "\n").encode()

    config_path.parent.mkdir(parents=True, exist_ok=True)
    if original is not None:
        descriptor, backup = tempfile.mkstemp(
            prefix=config_path.name + ".before-authority-", dir=config_path.parent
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
    print(f"  Added the authority policy to OpenCode instructions: {config_path}")


if __name__ == "__main__":
    try:
        install(Path(sys.argv[1]), Path(sys.argv[2]))
    except (OSError, ValueError) as error:
        sys.exit(f"  Cannot configure OpenCode instructions: {error}")
