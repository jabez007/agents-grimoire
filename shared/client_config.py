"""Client configuration paths, TOML values, and atomic writes shared by setup."""

import json
import os
import shutil
import tempfile
from pathlib import Path


def config_path(cli):
    home = Path.home()
    pi_home = Path(
        os.environ.get("PI_CODING_AGENT_DIR") or home / ".pi/agent"
    ).expanduser()
    return {
        "claude": (
            Path(os.environ["CLAUDE_CONFIG_DIR"]).expanduser() / ".claude.json"
            if os.environ.get("CLAUDE_CONFIG_DIR")
            else home / ".claude.json"
        ),
        "codex": Path(os.environ.get("CODEX_HOME") or home / ".codex") / "config.toml",
        "gemini": home / ".gemini/settings.json",
        "antigravity": home / ".gemini/config/mcp_config.json",
        "opencode": home / ".config/opencode/opencode.json",
        "pi": pi_home / "mcp.json",
    }[cli]


def toml_value(value):
    if isinstance(value, dict):
        return (
            "{ "
            + ", ".join(f"{json.dumps(k)} = {toml_value(v)}" for k, v in value.items())
            + " }"
        )
    return json.dumps(value, ensure_ascii=False)


def write_config(path, original, rendered, integration):
    path.parent.mkdir(parents=True, exist_ok=True)
    if original is not None:
        descriptor, backup = tempfile.mkstemp(
            prefix=path.name + f".before-{integration}-", dir=path.parent
        )
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(original)
        print(f"  Backed up config: {backup}")
    descriptor, temporary = tempfile.mkstemp(
        prefix="." + path.name + ".", dir=path.parent
    )
    try:
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(rendered)
        if original is not None:
            shutil.copymode(path, temporary)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)
