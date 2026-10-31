"""Install a pinned TokenEconomizer bundle and register selected native clients."""

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

SOURCE = "https://github.com/microsoft/TokenEconomizer.git"
REVISION = "e428fc91b0f8ffecb5a596d56b14fe2f1485a5f9"
VERSION = "0.1.0"
MARKETPLACE = "tokeneconomizer"
PLUGIN = "tokeneconomizer@tokeneconomizer"
RECEIPT = ".agents-grimoire.json"
SUPPORTED = {"claude": ((2, 1, 300), (2, 1, 310)), "codex": ((0, 153, 1), (0, 164, 0))}
DEFAULTS = {"toolprune": "propose", "microskills": "off", "loopguard": "nudge"}


def bundle_path():
    return Path.home() / ".local/share/agents-grimoire/tokeneconomizer/marketplace"


def settings_path():
    root = os.environ.get("TOKENECONOMIZER_HOME") or str(
        Path.home() / ".tokeneconomizer"
    )
    return Path(root).absolute() / "config.json"


def run(arguments, **kwargs):
    """Bound external commands and leave authentication and hook trust to the client."""
    return subprocess.run(
        [str(arg) for arg in arguments],
        check=True,
        text=True,
        capture_output=True,
        stdin=subprocess.DEVNULL,
        timeout=180,
        **kwargs,
    ).stdout


def read_object(path):
    value = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        # Match the other installers: malformed external configuration is a value error.
        raise ValueError(f"Expected a JSON object in {path}; the file was preserved")  # noqa: TRY004
    return value


def validate_bundle(bundle):
    """Reject incomplete bundles before executing or registering them."""
    receipt = read_object(bundle / RECEIPT)
    if receipt != {"revision": REVISION, "version": VERSION}:
        raise ValueError(
            "TokenEconomizer bundle does not match the pinned revision; rerun --install-tokeneconomizer"
        )
    for client in ("claude", "codex"):
        manifest = read_object(
            bundle / "tokeneconomizer" / f".{client}-plugin/plugin.json"
        )
        if manifest.get("name") != MARKETPLACE or manifest.get("version") != VERSION:
            raise ValueError(f"Unexpected TokenEconomizer {client} manifest")
    required = (
        "lib/tokeneconomizer/plugin/cli.py",
        "scripts/te_bootstrap.py",
        "LICENSE",
    )
    for relative in required:
        if not (bundle / "tokeneconomizer" / relative).is_file():
            raise ValueError(f"Incomplete TokenEconomizer bundle: missing {relative}")
    if not os.access(bundle / "tokeneconomizer/scripts/te", os.X_OK):
        raise ValueError("TokenEconomizer launcher is not executable")
    market = read_object(bundle / ".claude-plugin/marketplace.json")
    entries = market.get("plugins", [])
    expected = {"name": MARKETPLACE, "source": "./tokeneconomizer"}
    if (
        market.get("name") != MARKETPLACE
        or not isinstance(entries, list)
        or len(entries) != 1
    ):
        raise ValueError("Unexpected TokenEconomizer marketplace manifest")
    if not isinstance(entries[0], dict) or any(
        entries[0].get(key) != value for key, value in expected.items()
    ):
        raise ValueError("Unexpected TokenEconomizer marketplace manifest")


def verify_runtime(bundle):
    """Use disposable state; verification must never learn from the user's sessions."""
    with tempfile.TemporaryDirectory(prefix="grimoire-te-check-") as temporary:
        environment = {
            key: value for key, value in os.environ.items() if not key.startswith("TE_")
        }
        environment.update(TOKENECONOMIZER_HOME=temporary, PYTHONDONTWRITEBYTECODE="1")
        output = run(
            [
                sys.executable,
                bundle / "tokeneconomizer/scripts/te_bootstrap.py",
                "cli",
                "--host",
                "codex",
                "config",
            ],
            env=environment,
            cwd=temporary,
        )
        config = json.loads(output)
        if config.get("toolprune", {}).get("toolprune") != "auto":
            raise ValueError("TokenEconomizer runtime configuration check failed")


def build_bundle(stage):
    source, bundle = stage / "source", stage / "marketplace"
    environment = dict(os.environ, GIT_TERMINAL_PROMPT="0", PYTHONDONTWRITEBYTECODE="1")
    run(["git", "init", "--quiet", source], env=environment)
    run(
        ["git", "-C", source, "fetch", "--depth", "1", SOURCE, REVISION],
        env=environment,
    )
    run(
        ["git", "-C", source, "checkout", "--quiet", "--detach", "FETCH_HEAD"],
        env=environment,
    )
    if (
        run(["git", "-C", source, "rev-parse", "HEAD"], env=environment).strip()
        != REVISION
    ):
        raise ValueError("TokenEconomizer checkout does not match the pinned commit")
    run(
        [sys.executable, source / "scripts/build_plugin.py", "--out", bundle],
        env=environment,
    )
    for name in ("LICENSE", "NOTICE"):
        if (source / name).is_file():
            shutil.copy2(source / name, bundle / "tokeneconomizer" / name)
    (bundle / RECEIPT).write_text(
        json.dumps({"revision": REVISION, "version": VERSION}) + "\n", encoding="utf-8"
    )
    validate_bundle(bundle)
    verify_runtime(bundle)
    return bundle


def install():
    destination = bundle_path()
    if destination.is_symlink():
        raise ValueError(f"Refusing to replace a symlink: {destination}")
    if destination.exists():
        receipt = read_object(destination / RECEIPT)
        if receipt == {"revision": REVISION, "version": VERSION}:
            validate_bundle(destination)
            verify_runtime(destination)
            print(f"TokenEconomizer {REVISION[:7]} already installed: {destination}")
            return
        if not re.fullmatch(r"[0-9a-f]{40}", str(receipt.get("revision", ""))):
            raise ValueError(
                f"Refusing to replace an unmanaged directory: {destination}"
            )
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(
        prefix=".install-", dir=destination.parent
    ) as temporary:
        stage = Path(temporary)
        bundle = build_bundle(stage)
        backup = stage / "previous"
        if destination.exists():
            destination.rename(backup)
        try:
            bundle.rename(destination)
        except OSError:
            if backup.exists():
                backup.rename(destination)
            raise
    print(f"Installed TokenEconomizer {REVISION[:7]}: {destination}")


def check_client(client):
    if client not in SUPPORTED:
        print(
            f"  {client}: TokenEconomizer registration is not supported by grimoire; skipped"
        )
        return
    version = run([client, "--version"])
    match = re.search(r"\b(\d+)\.(\d+)\.(\d+)\b", version)
    minimum, maximum = SUPPORTED[client]
    if not match or tuple(map(int, match.groups())) < minimum:
        raise ValueError(
            f"TokenEconomizer requires {client} >= {'.'.join(map(str, minimum))}"
        )
    if tuple(map(int, match.groups())) > maximum:
        print(
            f"  {client}: newer than TokenEconomizer's tested range; verify hooks after restarting"
        )
    for args in (("marketplace", "list", "--help"), ("list", "--help")):
        if "--json" not in run([client, "plugin", *args]):
            raise ValueError(
                f"TokenEconomizer needs {client} plugin listing with --json; update the client"
            )


def client_rows(client, marketplaces=False):
    args = [client, "plugin"]
    if marketplaces:
        args.append("marketplace")
    args.extend(["list", "--json"])
    if client == "codex" and not marketplaces:
        args.extend(["--marketplace", MARKETPLACE])
    document = json.loads(run(args))
    if client == "codex":
        if not isinstance(document, dict):
            raise ValueError(
                "Unrecognized codex plugin listing; no registration attempted"
            )
        document = document.get("marketplaces" if marketplaces else "installed")
    if not isinstance(document, list) or any(
        not isinstance(row, dict) for row in document
    ):
        raise ValueError(
            f"Unrecognized {client} plugin listing; no registration attempted"
        )
    return document


def registered_marketplace(client, bundle):
    rows = [
        row
        for row in client_rows(client, marketplaces=True)
        if row.get("name") == MARKETPLACE
    ]
    if not rows:
        return False
    field = "root" if client == "codex" else "path"
    if len(rows) != 1 or rows[0].get(field) != str(bundle):
        raise ValueError(
            f"{client}: existing TokenEconomizer marketplace has another source; preserved. "
            "Remove it explicitly before registering the grimoire bundle"
        )
    return True


def installed_plugin(client):
    key = "pluginId" if client == "codex" else "id"
    rows = [row for row in client_rows(client) if row.get(key) == PLUGIN]
    if len(rows) > 1:
        raise ValueError(f"{client}: multiple TokenEconomizer installations; preserved")
    if rows and client == "claude" and rows[0].get("scope") != "user":
        raise ValueError(
            "claude: existing TokenEconomizer installation is not user-scoped; preserved"
        )
    return rows[0] if rows else None


def initialize_settings():
    path = settings_path()
    path.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    try:
        descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except FileExistsError:
        read_object(path)
        print(f"  Preserved existing TokenEconomizer settings: {path}")
        return
    with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
        json.dump(DEFAULTS, stream, indent=2)
        stream.write("\n")
    print(f"  Initialized shared TokenEconomizer settings: {path}")
    print(
        "  Tool pruning proposes changes; micro-skills are off; the loop guard is on."
    )


def register(client):
    if client not in SUPPORTED:
        return
    bundle = bundle_path()
    validate_bundle(bundle)
    if client == "codex":
        # Codex refuses even local plugin commands when a custom CODEX_HOME is absent.
        Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex").mkdir(
            parents=True, exist_ok=True
        )
    known = registered_marketplace(client, bundle)
    existing = installed_plugin(client)
    if existing and existing.get("enabled") is False:
        print(f"  {client}: TokenEconomizer is disabled; preserved without enabling it")
        return
    initialize_settings()
    if not known:
        run([client, "plugin", "marketplace", "add", bundle])
    action = "add" if client == "codex" else "update" if existing else "install"
    arguments = [client, "plugin", action, PLUGIN]
    if client == "claude" and action == "install":
        arguments.extend(["--scope", "user"])
    run(arguments)
    result = installed_plugin(client)
    if (
        not result
        or result.get("enabled") is not True
        or result.get("version") != VERSION
    ):
        raise ValueError(
            f"{client}: TokenEconomizer registration did not produce an enabled {VERSION} plugin"
        )
    print(f"  Registered TokenEconomizer for {client}. Restart the client.")
    if client == "codex":
        print(
            "  Codex: review and trust TokenEconomizer hooks with /hooks, then restart again."
        )
    else:
        print(
            "  Claude: run /tokeneconomizer:toolprune refresh-catalog once, and after client updates."
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    action = parser.add_mutually_exclusive_group(required=True)
    action.add_argument("--install", action="store_true")
    action.add_argument("--check", action="store_true")
    action.add_argument("--check-client")
    action.add_argument("--register")
    args = parser.parse_args()
    try:
        if args.install:
            install()
        elif args.check:
            validate_bundle(bundle_path())
        elif args.check_client:
            check_client(args.check_client)
        else:
            register(args.register)
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        print(f"Error: TokenEconomizer setup failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
