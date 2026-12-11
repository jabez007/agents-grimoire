"""MCP server configuration and registration for supported clients."""

import copy
import json
from pathlib import Path
import sys
import tomllib

# Allow imports when setup scripts run by path from any working directory.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from shared.client_config import config_path, toml_value, write_config


def local_server(cli, executable, arguments=(), environment=None):
    """Render a stdio command in the selected client's MCP format."""
    entry = {"command": str(executable), "args": list(arguments)}
    if environment is not None:
        entry["env"] = environment
    if cli == "codex":
        entry["startup_timeout_sec"] = 120
    elif cli == "opencode":
        entry = {"type": "local", "command": [str(executable), *arguments],
                 "enabled": True, "timeout": 120000}
        if environment is not None:
            entry["environment"] = environment
    return entry


class ClientConfig:
    """Read one client file and append a server without replacing other settings."""

    def __init__(self, cli, integration):
        path = config_path(cli)
        if cli == "opencode" and path.with_suffix(".jsonc").exists():
            raise ValueError(f"{path.with_suffix('.jsonc')} exists; add {integration} there manually")
        self.path = path.resolve()
        self.integration = integration
        self.cli = cli
        self.original = self.path.read_bytes() if self.path.exists() else None
        self.text = self.original.decode("utf-8") if self.original is not None else ""
        self.data = tomllib.loads(self.text) if cli == "codex" else json.loads(self.text) if self.text.strip() else {}
        if not isinstance(self.data, dict):
            raise ValueError("config must be an object/table")
        self.key = "mcp_servers" if cli == "codex" else "mcp" if cli == "opencode" else "mcpServers"
        self.servers = self.data.get(self.key, {})
        if not isinstance(self.servers, dict):
            raise ValueError("MCP servers must be an object/table")
        if cli == "opencode" and isinstance(self.servers.get("servers"), dict) and "type" not in self.servers["servers"]:
            raise ValueError(f"OpenCode 2 MCP configuration detected; configure {integration} there manually until setup supports that format")

    def add_server(self, entry):
        expected = copy.deepcopy(self.data)
        expected.setdefault(self.key, {})[self.integration] = entry
        if self.cli == "codex":
            # Parse the result to reject sealed inline tables and conflicting TOML.
            rendered = self.text + f"\n[mcp_servers.{self.integration}]\n"
            rendered += "".join(f"{key} = {toml_value(value)}\n" for key, value in entry.items())
            if tomllib.loads(rendered) != expected:
                raise ValueError(f"cannot safely append {self.integration} to this TOML structure; add it manually")
        else:
            rendered = json.dumps(expected, indent=2, ensure_ascii=False) + "\n"
        write_config(self.path, self.original, rendered.encode("utf-8"), self.integration)


def nonempty_string(value):
    return isinstance(value, str) and bool(value.strip())


def string_arguments(value):
    return isinstance(value, list) and all(isinstance(argument, str) for argument in value)


def valid_server_transport(cli, entry):
    """Validate the command or remote address required by the client's format."""
    if not isinstance(entry, dict):
        return False
    command = entry.get("command")
    if cli == "opencode":
        if entry.get("type") == "remote":
            return nonempty_string(entry.get("url"))
        return (entry.get("type") == "local" and string_arguments(command)
                and bool(command) and nonempty_string(command[0]))
    if "command" in entry:
        return nonempty_string(command) and string_arguments(entry.get("args", []))
    # Antigravity still accepts its legacy serverUrl key for a remote server.
    remote_keys = ("url", "serverUrl") if cli == "antigravity" else ("url",)
    return any(nonempty_string(entry.get(key)) for key in remote_keys)


def register_server(cli, integration, entry, label):
    config = ClientConfig(cli, integration)
    if integration in config.servers:
        existing = config.servers[integration]
        if not valid_server_transport(cli, existing):
            raise ValueError(f"existing {label} entry is invalid; expected a nonempty command or remote URL "
                             "in the client's MCP format; repair it manually")
        print(f"  Preserved existing {label} entry for {cli}: {config.path}")
        return
    config.add_server(entry)
    print(f"  Configured local {label} for {cli}: {config.path}")
