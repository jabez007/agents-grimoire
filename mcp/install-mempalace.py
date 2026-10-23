#!/usr/bin/env python3
"""Register an installed local MemPalace server without starting or initializing it."""

import copy
import json
from pathlib import Path
import sys
import tomllib

from client_config import config_path, write_config


def install(cli, executable):
    path = config_path(cli)
    if cli == "opencode" and path.with_suffix(".jsonc").exists():
        raise ValueError(f"{path.with_suffix('.jsonc')} exists; add MemPalace there manually")
    path = path.resolve()
    original = path.read_bytes() if path.exists() else None
    text = original.decode("utf-8") if original is not None else ""
    config = tomllib.loads(text) if cli == "codex" else json.loads(text) if original is not None else {}
    if not isinstance(config, dict):
        raise ValueError("config must be an object/table")
    key = "mcp_servers" if cli == "codex" else "mcp" if cli == "opencode" else "mcpServers"
    servers = config.get(key, {})
    if not isinstance(servers, dict):
        raise ValueError("MCP servers must be an object/table")
    if cli == "opencode" and isinstance(servers.get("servers"), dict) and "type" not in servers["servers"]:
        raise ValueError("OpenCode 2 MCP configuration detected; configure MemPalace there manually until setup supports that format")
    if "mempalace" in servers:
        if not isinstance(servers["mempalace"], dict) or not servers["mempalace"]:
            raise ValueError("existing MemPalace entry is invalid; repair it manually")
        print(f"  Preserved existing MemPalace entry for {cli}: {path}")
        return

    command = str(Path(executable).absolute())
    environment = {"ANONYMIZED_TELEMETRY": "false"}
    entry = {"command": command, "args": ["--transport", "stdio"], "env": environment}
    if cli == "codex":
        entry["startup_timeout_sec"] = 120
    elif cli == "opencode":
        entry = {"type": "local", "command": [command, "--transport", "stdio"],
                 "enabled": True, "timeout": 120000, "environment": environment}

    expected = copy.deepcopy(config)
    expected.setdefault(key, {})["mempalace"] = entry
    if cli == "codex":
        # Keep existing TOML comments and formatting; reject sealed inline tables.
        rendered = text + "\n[mcp_servers.mempalace]\n"
        for name, value in entry.items():
            if name != "env":
                rendered += f"{name} = {json.dumps(value)}\n"
        rendered += '\n[mcp_servers.mempalace.env]\nANONYMIZED_TELEMETRY = "false"\n'
        if tomllib.loads(rendered) != expected:
            raise ValueError("cannot safely append MemPalace to this TOML structure; add it manually")
    else:
        rendered = json.dumps(expected, indent=2, ensure_ascii=False) + "\n"
    write_config(path, original, rendered.encode("utf-8"), "mempalace")
    print(f"  Configured local MemPalace for {cli}: {path}")


if __name__ == "__main__":
    try:
        install(sys.argv[1], sys.argv[2])
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot configure MemPalace: {error}")
