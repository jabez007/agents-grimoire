#!/usr/bin/env python3
"""Drive real setup in owned scratch state and retain evidence outside it."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

MARKER = ".grimoire-verification.json"


def validate_paths(source, state, evidence):
    if state == source or state in source.parents or source in state.parents:
        raise ValueError("Keep pilot state outside the source checkout")
    if evidence == state or state in evidence.parents:
        raise ValueError("Keep evidence outside disposable state")
    return {"source": str(source), "evidence": str(evidence)}


def owned_state(source, state, evidence):
    expected = validate_paths(source, state, evidence)
    if json.loads((state / MARKER).read_text()) != expected:
        raise ValueError("State ownership marker does not match this run")


def doctor(source, state, evidence):
    owned_state(source, state, evidence)
    for path in (source / "setup.sh", state / "bin/pi", state / "bin/python3"):
        if not path.is_file() or not os.access(path, os.X_OK):
            raise ValueError(f"Required executable is unavailable: {path}")


def run(command, source, state, evidence):
    if command == "launch":
        # Validate topology before creating or deleting any resource.
        identity = validate_paths(source, state, evidence)
        state.mkdir(parents=True)
        (state / "home").mkdir()
        (state / "bin").mkdir()
        (state / MARKER).write_text(json.dumps(identity))
        pi = state / "bin/pi"
        pi.write_text("#!/bin/sh\nexit 0\n")
        pi.chmod(0o755)
        (state / "bin/python3").symlink_to(sys.executable)
        doctor(source, state, evidence)
    elif command == "doctor":
        doctor(source, state, evidence)
    elif command == "drive":
        doctor(source, state, evidence)
        evidence.mkdir(parents=True, exist_ok=True)
        env = dict(os.environ, HOME=str(state / "home"), PATH=f"{state / 'bin'}:/usr/bin:/bin")
        env["XDG_CONFIG_HOME"] = str(state / "home/.config")
        for name in ("CODEX_HOME", "PI_CODING_AGENT_DIR"):
            env.pop(name, None)
        invocation = [str(source / "setup.sh"), "--only=pi", "none"]
        (evidence / "command.json").write_text(json.dumps(invocation))
        result = subprocess.run(invocation, cwd=source, env=env, input="", text=True,
                                capture_output=True, timeout=90)
        (evidence / "stdout.txt").write_text(result.stdout)
        (evidence / "stderr.txt").write_text(result.stderr)
        (evidence / "exit-code.txt").write_text(str(result.returncode))
        result.check_returncode()
        pi_home = state / "home/.pi/agent"
        policy = (source / "instructions/authority.md").read_text()
        if policy not in (pi_home / "AGENTS.md").read_text():
            raise ValueError("Installed authority policy differs from source")
        # Pi reads skills from the shared folder, not its agent folder.
        skills = sorted(path for path in (source / "skills").iterdir() if path.is_dir())
        for skill in skills:
            installed = state / "home/.agents/skills" / skill.name
            if not installed.is_symlink() or installed.resolve() != skill.resolve():
                raise ValueError(f"Wrong installed skill link: {skill.name}")
        prompt = (pi_home / "prompts/commit.md").read_text()
        if "!{" in prompt or "Run `git diff --staged` and read its output." not in prompt:
            raise ValueError("The commit prompt was not converted for Pi")
        if any((state / "home" / name).exists() for name in (".codex", ".claude", ".gemini")):
            raise ValueError("Unselected client configuration was created")
        proof = {"command": invocation, "exit_code": result.returncode,
                 "authority_matches": True, "skills": [skill.name for skill in skills],
                 "commit_prompt_converted": True, "unselected_clients_untouched": True,
                 "external_boundary": "Pi discovery executable is a stub; setup is real"}
        (evidence / "proof.json").write_text(json.dumps(proof, indent=2) + "\n")
    elif command == "cleanup":
        owned_state(source, state, evidence)
        shutil.rmtree(state)
    return {"command": command, "state_exists": state.exists(),
            "proof_exists": (evidence / "proof.json").exists()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("launch", "doctor", "drive", "cleanup"))
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--state", type=Path, required=True)
    parser.add_argument("--evidence", type=Path, required=True)
    args = parser.parse_args()
    print(json.dumps(run(args.command, args.source.resolve(), args.state.resolve(), args.evidence.resolve())))


if __name__ == "__main__":
    main()
