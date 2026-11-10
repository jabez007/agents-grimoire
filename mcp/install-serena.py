#!/usr/bin/env python3
"""Install pinned Serena or register it without starting the server."""

import argparse
import copy
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

# Allow direct execution by path from any working directory.
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from client_config import ClientConfig, local_server

from shared.client_config import toml_value, write_config

# Serena v2.0.0. Pin the commit so a moved tag cannot change the installed code.
SERENA_SOURCE = "git+https://github.com/oraios/serena@4c4268f9c0adf8743a75e6dda2ef1fa635f34cc3"
SERENA_VERSION = "2.0.0"
USAGE_ENV = "SERENA_USAGE_REPORTING"
DASHBOARD_FLAG = "--enable-web-dashboard"


def without_dashboard(arguments):
    if not isinstance(arguments, list) or any(not isinstance(arg, str) for arg in arguments):
        raise ValueError("Serena arguments must be an array of strings")
    result = []
    index = 0
    while index < len(arguments):
        argument = arguments[index]
        if argument == DASHBOARD_FLAG:
            # Replace any previous setting, including repeated flags.
            if index + 1 < len(arguments):
                if arguments[index + 1].lower() not in ("true", "false", "1", "0", "yes", "no", "on", "off", "t", "f", "y", "n"):
                    raise ValueError("Serena dashboard flag needs a boolean value")
                index += 1
        elif not argument.startswith(DASHBOARD_FLAG + "="):
            result.append(argument)
        index += 1
    return [*result, DASHBOARD_FLAG, "false"]


def install_runtime(uv, bin_dir):
    """Install an isolated persistent tool, then verify it without starting MCP."""
    bin_dir = bin_dir.expanduser().absolute()
    environment = dict(os.environ, UV_TOOL_BIN_DIR=str(bin_dir), SERENA_USAGE_REPORTING="false")
    print(f"Installing Serena {SERENA_VERSION} (explicitly requested)...", flush=True)
    subprocess.run([str(uv), "tool", "install", "--python", sys.executable,
                    "--no-python-downloads", "--no-config", "--default-index", "https://pypi.org/simple",
                    SERENA_SOURCE], env=environment, check=True)
    executable = bin_dir / "serena"
    # Importing Serena creates its global memory directory, even for --version.
    # Keep verification state out of both the user's Serena home and the project.
    with tempfile.TemporaryDirectory(prefix="grimoire-serena-verify-") as temporary:
        verification_env = dict(environment, SERENA_HOME=temporary)
        result = subprocess.run([str(executable), "--version"], env=verification_env, cwd=temporary,
                                capture_output=True, text=True, timeout=30, check=True)
        if result.stdout.strip() not in (f"Serena {SERENA_VERSION}", f"Serena {SERENA_VERSION}-4c4268f9"):
            raise ValueError(f"Serena installation did not provide the pinned version {SERENA_VERSION}: {executable}")
        subprocess.run([str(executable), "start-mcp-server", "--help"], env=verification_env, cwd=temporary,
                       capture_output=True, text=True, timeout=30, check=True)
    print(f"  Installed and verified Serena {SERENA_VERSION}: {executable}")


def configuration(cli, launcher, installed=False):
    context = {"claude": "claude-code", "codex": "codex", "antigravity": "antigravity"}.get(cli, "ide")
    args = ["start-mcp-server", "--context", context]
    if not installed:
        args = ["--from", SERENA_SOURCE, "serena", *args]
    if cli != "antigravity":
        args.append("--project-from-cwd")
    args = without_dashboard(args)
    return local_server(cli, launcher, args, {USAGE_ENV: "false"})


def update_codex_environment(text, expected, environment):
    """Accept a small text edit only if parsing proves it made exactly the intended change."""
    import tomllib

    assignment = f'{USAGE_ENV} = "false"\n'
    candidates = [text + "\n[mcp_servers.serena.env]\n" + assignment]
    for match in re.finditer(r"(?m)^[ \t]*[^\n]+(?:\n|$)", text):
        line = match.group()
        replacement = None
        if re.match(rf'[ \t]*(?:{USAGE_ENV}|"{USAGE_ENV}"|\'{USAGE_ENV}\')[ \t]*=', line):
            replacement = assignment
        elif re.match(r'[ \t]*(?:env|"env"|\'env\')[ \t]*=', line):
            replacement = f"env = {toml_value(environment)}\n"
        elif line.lstrip().startswith("["):
            replacement = line.rstrip("\n") + "\n" + assignment
        if replacement is not None:
            candidates.append(text[:match.start()] + replacement + text[match.end():])
    for candidate in candidates:
        try:
            if tomllib.loads(candidate) == expected:
                return candidate
        except tomllib.TOMLDecodeError:
            continue
    raise ValueError("cannot safely update Serena's TOML environment; set SERENA_USAGE_REPORTING = 'false' in mcp_servers.serena.env manually")


def update_codex_value(text, expected, name, value):
    """Edit a value or multiline array only when parsing proves the intended change."""
    import tomllib

    assignment = f"{name} = {toml_value(value)}\n"
    lines = text.splitlines(keepends=True)
    for index, line in enumerate(lines):
        if re.match(rf'[ \t]*(?:{name}|"{name}"|\'{name}\')[ \t]*=', line):
            candidates = (
                "".join(lines[:index]) + assignment + "".join(lines[end:])
                for end in range(index + 1, len(lines) + 1)
            )
        elif line.lstrip().startswith("["):
            candidates = ["".join(lines[:index + 1]).rstrip("\n") + "\n" + assignment + "".join(lines[index + 1:])]
        else:
            continue
        for candidate in candidates:
            try:
                if tomllib.loads(candidate) == expected:
                    return candidate
            except tomllib.TOMLDecodeError:
                continue
    raise ValueError(f"cannot safely update Serena's TOML {name}; configure it manually")


def installed_arguments(cli, existing, arguments, launcher):
    """Switch this pinned uvx launch to the installed executable, preserving options."""
    prefix = ["--from", SERENA_SOURCE, "serena"]
    if cli == "opencode":
        if len(arguments) >= 4 and Path(arguments[0]).name == "uvx" and arguments[1:4] == prefix:
            return [launcher, *arguments[4:]], None
    elif isinstance(existing["command"], str) and Path(existing["command"]).name == "uvx" and arguments[:3] == prefix:
        return arguments[3:], launcher
    return arguments, None


def install(cli, launcher, installed=False):
    entry = configuration(cli, launcher, installed)
    document = ClientConfig(cli, "serena")
    path, original, text = document.path, document.original, document.text
    config, servers = document.data, document.servers
    if "serena" in servers:
        existing = servers["serena"]
        if not isinstance(existing, dict) or "command" not in existing:
            raise ValueError("cannot disable usage reporting for a remote or invalid Serena entry; configure the server's environment manually")
        env_key = "environment" if cli == "opencode" else "env"
        environment = existing.get(env_key, {})
        if not isinstance(environment, dict) or any(not isinstance(v, str) for v in environment.values()):
            raise ValueError("Serena environment must be an object/table of strings")
        expected = copy.deepcopy(config)
        updated = expected[document.key]["serena"]
        updated_env = updated.setdefault(env_key, {})
        updated_env[USAGE_ENV] = "false"
        if cli == "codex":
            rendered = text
            if environment.get(USAGE_ENV) != "false":
                rendered = update_codex_environment(rendered, expected, updated_env)
        arguments_key = "command" if cli == "opencode" else "args"
        arguments = existing.get(arguments_key, [])
        updated_arguments = without_dashboard(arguments)
        command = None
        if installed:
            updated_arguments, command = installed_arguments(cli, existing, updated_arguments, launcher)
        updated[arguments_key] = updated_arguments
        if expected == config:
            print(f"  Serena already configured for {cli}, usage reporting and dashboard disabled: {path}")
            return
        if cli == "codex":
            if updated[arguments_key] != arguments:
                rendered = update_codex_value(rendered, expected, "args", updated[arguments_key])
        if command is not None:
            updated["command"] = command
            if cli == "codex":
                rendered = update_codex_value(rendered, expected, "command", command)
        if cli != "codex":
            rendered = json.dumps(expected, indent=2, ensure_ascii=False) + "\n"
        write_config(path, original, rendered.encode("utf-8"), "serena")
        print(f"  Updated Serena for {cli}, usage reporting and dashboard disabled, preserving other settings: {path}")
        return

    document.add_server(entry)
    print(f"  Configured Serena for {cli}, usage reporting and dashboard disabled: {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", type=Path, metavar="UV")
    parser.add_argument("--bin-dir", type=Path, default=Path.home() / ".local/bin")
    parser.add_argument("--installed", action="store_true")
    parser.add_argument("client", nargs="?", choices=("claude", "codex", "gemini", "antigravity", "opencode", "pi"))
    parser.add_argument("launcher", nargs="?")
    args = parser.parse_args()
    if args.install:
        if args.client or args.launcher or args.installed:
            parser.error("--install cannot be combined with registration")
        install_runtime(args.install, args.bin_dir)
    elif args.client and args.launcher:
        install(args.client, args.launcher, args.installed)
    else:
        parser.error("specify --install UV or CLIENT LAUNCHER")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        message = f"Cannot set up Serena: {error}"
        for stream in ("stdout", "stderr"):
            output = getattr(error, stream, None)
            if isinstance(output, bytes):
                output = output.decode("utf-8", errors="replace")
            if output and output.strip():
                message += "\n" + output.strip()
        sys.exit(message)
