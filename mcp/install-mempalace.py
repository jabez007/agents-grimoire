#!/usr/bin/env python3
"""Register an installed local MemPalace server without starting or initializing it."""

from pathlib import Path
import sys

from client_config import local_server, register_server


def install(cli, executable):
    command = str(Path(executable).absolute())
    entry = local_server(cli, command, ["--transport", "stdio"], {"ANONYMIZED_TELEMETRY": "false"})
    register_server(cli, "mempalace", entry, "MemPalace")


if __name__ == "__main__":
    try:
        install(sys.argv[1], sys.argv[2])
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot configure MemPalace: {error}")
