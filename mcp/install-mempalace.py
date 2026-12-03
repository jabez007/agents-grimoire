#!/usr/bin/env python3
"""Register an installed local MemPalace server without starting or initializing it."""

from pathlib import Path
import sys

from client_config import local_server, register_server

SERVER_ENV = {
    "ANONYMIZED_TELEMETRY": "false",
    # MemPalace's stdio server exits after 8 idle hours by default. Clients do
    # not restart it, so long-lived sessions lose memory until a manual
    # reconnect. The server already exits when its client closes stdin.
    "MEMPALACE_MCP_IDLE_HOURS": "0",
}


def install(cli, executable):
    command = str(Path(executable).absolute())
    entry = local_server(cli, command, ["--transport", "stdio"], SERVER_ENV)
    register_server(cli, "mempalace", entry, "MemPalace")


if __name__ == "__main__":
    try:
        install(sys.argv[1], sys.argv[2])
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot configure MemPalace: {error}")
