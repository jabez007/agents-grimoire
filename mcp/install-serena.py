#!/usr/bin/env python3
"""Register Serena in one client's user config without starting the server."""

import copy
import json
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile


# Serena v2.0.0. Pin the commit so a moved tag cannot change the installed code.
SERENA_SOURCE = "git+https://github.com/oraios/serena@4c4268f9c0adf8743a75e6dda2ef1fa635f34cc3"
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


def configuration(cli, uvx):
    home = Path.home()
    pi_home = Path(os.environ.get("PI_CODING_AGENT_DIR") or home / ".pi/agent").expanduser()
    paths = {
        "claude": home / ".claude.json",
        "codex": Path(os.environ.get("CODEX_HOME") or home / ".codex") / "config.toml",
        "gemini": home / ".gemini/settings.json",
        "antigravity": home / ".gemini/config/mcp_config.json",
        "opencode": home / ".config/opencode/opencode.json",
        "pi": pi_home / "mcp.json",
    }
    context = {"claude": "claude-code", "codex": "codex", "antigravity": "antigravity"}.get(cli, "ide")
    args = ["--from", SERENA_SOURCE, "serena", "start-mcp-server", "--context", context]
    if cli != "antigravity":
        args.append("--project-from-cwd")
    args = without_dashboard(args)
    entry = {"command": uvx, "args": args, "env": {USAGE_ENV: "false"}}
    if cli == "codex":
        entry["startup_timeout_sec"] = 120
    if cli == "opencode":
        entry = {
            "type": "local", "command": [uvx, *args], "enabled": True,
            "timeout": 120000, "environment": {USAGE_ENV: "false"},
        }
    return paths[cli], entry


def toml_value(value):
    if isinstance(value, dict):
        return "{ " + ", ".join(f"{json.dumps(k)} = {toml_value(v)}" for k, v in value.items()) + " }"
    return json.dumps(value, ensure_ascii=False)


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


def update_codex_arguments(text, expected, arguments):
    """Handle single-line and multiline arrays without rewriting unrelated TOML."""
    import tomllib

    assignment = f"args = {toml_value(arguments)}\n"
    lines = text.splitlines(keepends=True)
    for index, line in enumerate(lines):
        if re.match(r'[ \t]*(?:args|"args"|\'args\')[ \t]*=', line):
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
    raise ValueError("cannot safely update Serena's TOML arguments; add --enable-web-dashboard false manually")


def write_config(path, original, rendered):
    path.parent.mkdir(parents=True, exist_ok=True)
    if original is not None:
        descriptor, backup = tempfile.mkstemp(prefix=path.name + ".before-serena-", dir=path.parent)
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(original)
        print(f"  Backed up config: {backup}")
    descriptor, temporary = tempfile.mkstemp(prefix="." + path.name + ".", dir=path.parent)
    try:
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(rendered)
        if original is not None:
            shutil.copymode(path, temporary)
        os.replace(temporary, path)
    finally:
        if os.path.exists(temporary):
            os.unlink(temporary)


def install(cli, uvx):
    path, entry = configuration(cli, uvx)
    # Follow a dotfiles symlink and replace its target atomically.
    if cli == "opencode" and path.with_suffix(".jsonc").exists():
        raise ValueError(f"{path.with_suffix('.jsonc')} exists; add Serena there manually")
    path = path.resolve()
    original = path.read_bytes() if path.exists() else None
    text = original.decode("utf-8") if original is not None else ""

    if cli == "codex":
        try:
            import tomllib
        except ImportError as error:
            raise ValueError("Codex Serena setup requires Python 3.11 or newer") from error
        config = tomllib.loads(text)
        servers = config.get("mcp_servers", {})
    else:
        config = json.loads(text) if original is not None else {}
        if not isinstance(config, dict):
            raise ValueError("config must be a JSON object")
        key = "mcp" if cli == "opencode" else "mcpServers"
        servers = config.setdefault(key, {})
    if not isinstance(servers, dict):
        raise ValueError("MCP servers must be an object/table")
    if "serena" in servers:
        existing = servers["serena"]
        if not isinstance(existing, dict) or "command" not in existing:
            raise ValueError("cannot disable usage reporting for a remote or invalid Serena entry; configure the server's environment manually")
        env_key = "environment" if cli == "opencode" else "env"
        environment = existing.get(env_key, {})
        if not isinstance(environment, dict) or any(not isinstance(v, str) for v in environment.values()):
            raise ValueError("Serena environment must be an object/table of strings")
        expected = copy.deepcopy(config)
        server_key = "mcp_servers" if cli == "codex" else key
        updated = expected[server_key]["serena"]
        updated_env = updated.setdefault(env_key, {})
        updated_env[USAGE_ENV] = "false"
        if cli == "codex":
            rendered = text
            if environment.get(USAGE_ENV) != "false":
                rendered = update_codex_environment(rendered, expected, updated_env)
        arguments_key = "command" if cli == "opencode" else "args"
        arguments = existing.get(arguments_key, [])
        updated[arguments_key] = without_dashboard(arguments)
        if expected == config:
            print(f"  Serena already configured for {cli}, usage reporting and dashboard disabled: {path}")
            return
        if cli == "codex":
            if updated[arguments_key] != arguments:
                rendered = update_codex_arguments(rendered, expected, updated[arguments_key])
        else:
            rendered = json.dumps(expected, indent=2, ensure_ascii=False) + "\n"
        write_config(path, original, rendered.encode("utf-8"))
        print(f"  Disabled Serena usage reporting and dashboard for {cli}, preserving other settings: {path}")
        return

    if cli == "codex":
        # Append a table, retaining all existing TOML comments and formatting.
        addition = "\n[mcp_servers.serena]\n" + "".join(
            f"{key} = {toml_value(value)}\n" for key, value in entry.items()
        )
        rendered = text + ("\n" if text and not text.endswith("\n") else "") + addition
        parsed = tomllib.loads(rendered)
        if parsed["mcp_servers"]["serena"] != entry:
            raise ValueError("cannot append Serena to this TOML structure")
    else:
        servers["serena"] = entry
        rendered = json.dumps(config, indent=2, ensure_ascii=False) + "\n"
    write_config(path, original, rendered.encode("utf-8"))
    print(f"  Configured Serena for {cli}, usage reporting and dashboard disabled: {path}")


if __name__ == "__main__":
    try:
        install(sys.argv[1], sys.argv[2])
    except (OSError, ValueError) as error:
        sys.exit(f"Cannot configure Serena: {error}")
