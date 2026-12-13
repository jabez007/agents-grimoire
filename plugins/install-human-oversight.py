"""Install upstream human oversight tools and register selected harnesses."""

import argparse
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path


@dataclass(frozen=True)
class Tool:
    repo: str
    revision: str
    version: str
    skill: str
    files: tuple[str, ...]
    source_skill: str = ""
    required: tuple[str, ...] = ()


TOOLS = {
    "floorplan": Tool(
        "haydenschmitty/floorplan",
        "94f81b463b7617e06d873ac71323ce71644c8399",
        "0.11.0",
        "skills/floorplan",
        (
            ".agents/plugins/marketplace.json",
            ".claude-plugin",
            ".codex-plugin",
            "skills/floorplan",
            "CHECKSUMS.txt",
            "LICENSE",
            "package.json",
        ),
        required=(
            ".claude-plugin/plugin.json",
            ".claude-plugin/marketplace.json",
            ".codex-plugin/plugin.json",
            "skills/floorplan/workflow.json",
        ),
    ),
    "hunk": Tool(
        "modem-dev/hunk",
        "03f7ea41946da29e6e814165af70247fdca03912",
        "0.25.0",
        "hunk-review",
        ("LICENSE",),
        "packages/hunk/skills/hunk-review",
    ),
    "archify": Tool(
        "tt-a1i/archify",
        "2e11f96b56e28ac7061cc82b4f9f7ba38bcbba4d",
        "3.3.3",
        "archify",
        ("archify",),
        required=("archify/bin/archify.mjs", "archify/LICENSE", "archify/NOTICE"),
    ),
}
FLOORPLAN_ID = "floorplan@floorplan"
NATIVE_CLIENTS = ("claude", "codex")
# These clients all read ~/.agents/skills, so one link there serves them all.
SHARED_SKILL_CLIENTS = ("codex", "antigravity", "opencode", "pi", "poly")
SKILL_CLIENTS = ("claude", *SHARED_SKILL_CLIENTS)
# agy lists ~/.agents/skills starting with this release, as setup.sh's
# AGY_SHARED_SKILLS_VERSION records.
AGY_SHARED_SKILLS_VERSION = (1, 5, 16)
RECEIPT = ".agents-grimoire.json"
BUNDLE_FORMAT = 1


def run(*args, env=None):
    return subprocess.run(
        args,
        env=env,
        check=True,
        text=True,
        capture_output=True,
        stdin=subprocess.DEVNULL,
        timeout=180,
    ).stdout


def skill_dir(client):
    home = Path.home()
    if client in SHARED_SKILL_CLIENTS:
        return home.absolute() / ".agents/skills"
    return (
        Path(os.environ.get("CLAUDE_CONFIG_DIR") or home / ".claude").expanduser().absolute()
        / "skills"
    )


def old_skill_dir(client):
    """Return where earlier versions linked OpenCode or Pi skills."""
    home = Path.home()
    return {
        "opencode": home / ".config/opencode",
        "pi": Path(os.environ.get("PI_CODING_AGENT_DIR") or home / ".pi/agent"),
    }[client].expanduser().absolute() / "skills"


def copy_upstream(source, destination):
    if source.is_symlink() or any(path.is_symlink() for path in source.rglob("*")):
        raise ValueError(f"Unexpected symlink in upstream files: {source.name}")
    if source.is_dir():
        shutil.copytree(source, destination)
    else:
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(source, destination)


def configure_archify(skill):
    """Apply the installed skill's explicit-use and local-output defaults."""
    text = skill.read_text(encoding="utf-8")
    layout_changed = (
        "Archify skill layout changed. Review local defaults against the new pin."
    )
    header, delimiter, body = text.removeprefix("---\n").partition("\n---\n")
    if not text.startswith("---\n") or not delimiter:
        raise ValueError(layout_changed)
    # A YAML double-quoted value can wrap across lines and contain escaped quotes.
    header, count = re.subn(
        r'^description:[ \t]*"(?:[^"\\]|\\[\s\S])*"[ \t]*$',
        'description: "Create interactive diagrams and explainers, or inspect repository '
        'architecture. Use only when the user requests one of these outcomes."',
        header,
        flags=re.MULTILINE,
    )
    if count != 1:
        raise ValueError(layout_changed)
    replacements = {
        "Run commands from your working directory.": (
            "Run generation commands from the artifact directory. Pass the reviewed "
            "worktree root to commands that verify source evidence."
        ),
        "# Archify\n": (
            "# Archify\n\n"
            "Agents-Grimoire adjusts this skill's invocation and output defaults.\n\n"
            "[archify explainer: on-demand]\n\n"
            "Run Archify when the user requests its output.\n"
        ),
        "folder `.archify/<type>-<slug>-<YYYYMMDD-HHMMSS>/` there "
        "(local time, chosen once)": "private directory outside the checkout (`mktemp -d`)",
    }
    for original, replacement in replacements.items():
        if body.count(original) != 1:
            raise ValueError(layout_changed)
        body = body.replace(original, replacement, 1)
    skill.write_text(f"---\n{header}{delimiter}{body}", encoding="utf-8")


def checkout_bundle(stage, tool):
    source, bundle = stage / "source", stage / "bundle"
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0")
    run("git", "init", "--quiet", "--template=", source, env=env)
    url = f"https://github.com/{tool.repo}.git"
    git = ("git", "-C", source, "-c", "core.hooksPath=/dev/null")
    run(*git, "fetch", "--depth", "1", url, tool.revision, env=env)
    if run(*git, "rev-parse", "FETCH_HEAD", env=env).strip() != tool.revision:
        raise ValueError(f"Fetched revision does not match the pin for {tool.repo}")
    run(*git, "checkout", "--quiet", "--detach", "FETCH_HEAD", env=env)

    bundle.mkdir()
    for path in tool.files:
        copy_upstream(source / path, bundle / path)
    if tool.source_skill:
        copy_upstream(source / tool.source_skill, bundle / tool.skill)
    if tool.skill == "archify":
        configure_archify(bundle / tool.skill / "SKILL.md")
    (bundle / RECEIPT).write_text(
        json.dumps(
            {"repo": tool.repo, "revision": tool.revision, "format": BUNDLE_FORMAT}
        )
        + "\n",
        encoding="utf-8",
    )
    validate_bundle(bundle, tool)
    return bundle


def validate_bundle(bundle, tool):
    for path in (f"{tool.skill}/SKILL.md", *tool.required):
        if not (bundle / path).is_file():
            raise ValueError(f"Incomplete {tool.repo} bundle: missing {path}")
    for path in tool.files:
        if not (bundle / path).exists():
            raise ValueError(f"Incomplete {tool.repo} bundle: missing {path}")


def install_bundle(path, tool):
    if path.is_symlink():
        raise ValueError(f"Refusing to replace a symlink: {path}")
    if path.exists():
        marker = path / RECEIPT
        if not marker.is_file() or marker.is_symlink():
            raise ValueError(f"Refusing to replace an unmanaged path: {path}")
        record = json.loads(marker.read_text(encoding="utf-8"))
        if (
            not isinstance(record, dict)
            or record.get("repo") != tool.repo
            or not re.fullmatch(r"[0-9a-f]{40}", str(record.get("revision", "")))
        ):
            raise ValueError(f"Refusing to replace an unmanaged path: {path}")
        if (
            record["revision"] == tool.revision
            and record.get("format") == BUNDLE_FORMAT
        ):
            validate_bundle(path, tool)
            print(f"  {path.name} {tool.version} is already installed.")
            return

    if not shutil.which("git"):
        raise ValueError(f"Git is required to fetch {tool.repo}.")
    with tempfile.TemporaryDirectory(prefix=".install-", dir=path.parent) as temp:
        stage = Path(temp)
        bundle = checkout_bundle(stage, tool)
        previous = stage / "previous"
        if path.exists():
            path.rename(previous)
        try:
            bundle.rename(path)
        except OSError:
            if previous.exists():
                previous.rename(path)
            raise
    print(f"  Installed {path.name} {tool.version}: {path}")


def register_skill(client, skill, remove):
    target = skill_dir(client) / skill.name
    linked = target.is_symlink() and os.readlink(target) == str(skill)
    if linked:
        if remove:
            target.unlink()
            print(f"  {client}: removed {skill.name}")
    elif target.exists() or target.is_symlink():
        print(f"  {client}: preserved existing {target}", file=sys.stderr)
    elif not remove:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.symlink_to(skill, target_is_directory=True)
        print(f"  {client}: linked {target}")
        linked = True
    # Earlier versions linked OpenCode and Pi skills into their own folders,
    # which now only duplicate the shared link. Remove an old link that points
    # at this managed skill, on install only once the shared link is in place,
    # and never when the old folder is the shared one.
    if client in ("opencode", "pi") and (remove or linked):
        old = old_skill_dir(client) / skill.name
        if (
            old.parent.resolve() != target.parent.resolve()
            and old.is_symlink()
            and os.readlink(old) == str(skill)
        ):
            old.unlink()
            print(f"  {client}: removed old link {old}")


def native_rows(client, marketplace=False):
    args = ["marketplace"] if marketplace else []
    args += ["list", "--json"]
    if client == "codex" and not marketplace:
        args += ["--marketplace", "floorplan"]
    result = json.loads(run(client, "plugin", *args))
    if client == "codex" and isinstance(result, dict):
        result = result.get("marketplaces" if marketplace else "installed")
    if not isinstance(result, list) or any(not isinstance(row, dict) for row in result):
        raise ValueError(f"{client}: unexpected plugin listing. Update the harness.")
    return result


def floorplan_marketplace(client, path):
    rows = [
        row
        for row in native_rows(client, marketplace=True)
        if row.get("name") == "floorplan"
    ]
    field = "root" if client == "codex" else "path"
    if rows and (len(rows) != 1 or rows[0].get(field) != str(path)):
        raise ValueError(
            f"{client}: Floorplan marketplace has another source and was preserved."
        )
    return bool(rows)


def floorplan_plugin(client):
    field = "pluginId" if client == "codex" else "id"
    rows = [row for row in native_rows(client) if row.get(field) == FLOORPLAN_ID]
    if rows and (
        len(rows) != 1 or (client == "claude" and rows[0].get("scope") != "user")
    ):
        raise ValueError(
            f"{client}: non-user or multiple Floorplan installs were preserved."
        )
    return rows[0] if rows else None


def install_floorplan(client, path, version):
    known = floorplan_marketplace(client, path)
    existing = floorplan_plugin(client) if known or client == "claude" else None
    if not known and existing:
        raise ValueError(
            f"{client}: Floorplan plugin has no known marketplace and was preserved."
        )
    if existing and existing.get("enabled") is False:
        print(f"  {client}: preserved disabled Floorplan.")
        return
    if existing and existing.get("version") == version:
        print(f"  {client}: Floorplan {version} is already registered.")
        return
    if not known:
        run(client, "plugin", "marketplace", "add", path)
    if client == "codex":
        run(client, "plugin", "add", FLOORPLAN_ID)
    else:
        action = "update" if existing else "install"
        run(client, "plugin", action, FLOORPLAN_ID, "--scope", "user")
    result = floorplan_plugin(client)
    if (
        not result
        or result.get("version") != version
        or result.get("enabled") is not True
    ):
        raise ValueError(
            f"{client}: Floorplan {version} registration did not take effect."
        )
    print(f"  {client}: registered Floorplan {version}. Restart the harness.")


def remove_floorplan(client, path):
    if not shutil.which(client):
        if path.exists():
            print(
                f"  {client}: CLI missing. Reinstall it to remove any Floorplan registration."
            )
        return
    if not floorplan_marketplace(client, path):
        return
    if floorplan_plugin(client):
        if client == "codex":
            run(client, "plugin", "remove", FLOORPLAN_ID)
        else:
            run(client, "plugin", "uninstall", FLOORPLAN_ID, "--scope", "user")
    run(client, "plugin", "marketplace", "remove", "floorplan")
    print(f"  {client}: removed Floorplan registration.")


def selected_tools(parser, raw):
    tools = list(TOOLS) if raw == "all" else list(dict.fromkeys(raw.split(",")))
    if any(name not in TOOLS for name in tools):
        parser.error("select all or a comma-separated list of floorplan, hunk, archify")
    return tools


def agy_reads_shared_skills():
    """Return False for an agy too old to read ~/.agents/skills.

    Like setup.sh, count an agy whose version cannot be read as current.
    """
    try:
        output = run("agy", "--version")
    except (OSError, subprocess.SubprocessError):
        return True
    match = re.search(r"(\d+)\.(\d+)\.(\d+)", output)
    return not match or tuple(map(int, match.groups())) >= AGY_SHARED_SKILLS_VERSION


def plan_registrations(names, clients, install):
    # Removal still deletes the shared links an older agy cannot read.
    old_agy = install and "antigravity" in clients and not agy_reads_shared_skills()
    registrations = {}
    for name in names:
        supported = NATIVE_CLIENTS if name == "floorplan" else SKILL_CLIENTS
        if old_agy:
            supported = tuple(client for client in supported if client != "antigravity")
        registrations[name] = [client for client in clients if client in supported]
        for client in clients:
            if client == "antigravity" and old_agy and name != "floorplan":
                version = ".".join(map(str, AGY_SHARED_SKILLS_VERSION))
                print(
                    f"  antigravity: {name} needs agy {version} or newer"
                    " and was skipped."
                )
            elif client not in supported:
                print(
                    f"  {client}: {name} registration is unsupported and was skipped."
                )
    return registrations


def runtime_hint(name):
    if name == "hunk" and not shutil.which("hunk"):
        print(
            "  Hunk review requires the upstream hunk binary on PATH (tested with 0.25.0)."
        )
    if name in ("floorplan", "archify") and not shutil.which("node"):
        print(f"  {name} requires Node.js 18 or newer on PATH at runtime.")


def apply(action, names, registrations, root):
    for name in names:
        tool, path = TOOLS[name], root / name
        if action != "remove":
            install_bundle(path, tool)
            runtime_hint(name)
        for client in registrations[name]:
            if name != "floorplan":
                register_skill(client, path / tool.skill, remove=action == "remove")
            elif action == "remove":
                remove_floorplan(client, path)
            else:
                if client == "codex":
                    Path(
                        os.environ.get("CODEX_HOME") or Path.home() / ".codex"
                    ).expanduser().mkdir(parents=True, exist_ok=True)
                install_floorplan(client, path, tool.version)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("fetch", "install", "remove"))
    parser.add_argument("tools")
    parser.add_argument("--client", action="append", choices=SKILL_CLIENTS, default=[])
    args = parser.parse_args()
    if args.action == "fetch" and args.client:
        parser.error(
            "fetch does not accept --client. Use install to register a harness."
        )
    names = selected_tools(parser, args.tools)
    registrations = plan_registrations(names, args.client, args.action == "install")
    if args.action == "install" and not any(registrations.values()):
        parser.error(
            "no selected, installed harness supports these tools. Use fetch for standalone use."
        )

    root = Path.home() / ".local/share/agents-grimoire/oversight"
    root.mkdir(parents=True, exist_ok=True)
    with (root / ".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        apply(args.action, names, registrations, root)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        message = (error.stderr or error.stdout or "").strip()
        sys.exit(f"Error: {error.cmd[0]} failed (exit {error.returncode}). {message}")
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        sys.exit(f"Error: {error}")
