#!/usr/bin/env python3
"""Run a local Gitleaks scan and emit only finding locations, never excerpts."""

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

FINDINGS_EXIT = 10


def run(command, **kwargs):
    return subprocess.run(command, capture_output=True, text=True, errors="replace", **kwargs)


def file_identity(path):
    return {"path": str(path), "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}


def scan(args):
    result = {
        "scanner": "gitleaks",
        "status": "error",
        "findings": [],
        "checked_at": datetime.now(timezone.utc).isoformat(),
    }
    binary = shutil.which(args.gitleaks)
    if not binary:
        result.update(status="unavailable", error="Gitleaks is not installed or executable.")
        return result, 2
    binary = str(Path(binary).resolve())
    target = Path(args.target).resolve(strict=True)
    if not target.is_file() and not target.is_dir():
        raise ValueError("Target must be a regular file or directory.")
    cwd = target if target.is_dir() else target.parent
    if args.revision and args.mode != "git":
        raise ValueError("A revision applies only to Git scans.")
    if args.revision and not re.fullmatch(r"[A-Za-z0-9_./~^:@{}][A-Za-z0-9_./~^:@{}!-]*", args.revision):
        raise ValueError("Use one revision or range without flags or whitespace.")
    if args.mode == "git":
        root = run(["git", "-C", str(target), "rev-parse", "--show-toplevel"], timeout=10)
        if root.returncode or Path(root.stdout.strip()).resolve() != target:
            raise ValueError("Git scans must target the repository root. Use dir for a subtree.")
    version = run([binary, "version"], timeout=10)
    version_match = re.fullmatch(r"v?(\d+\.\d+\.\d+)(?:[-+][A-Za-z0-9.-]+)?", version.stdout.strip())
    if version.returncode or not version_match:
        raise ValueError("Could not identify the installed Gitleaks version.")
    result.update(version=version.stdout.strip(), mode=args.mode, target=str(target))
    command = [
        binary, args.mode, str(target), "--redact=100", "--no-banner", "--no-color",
        "--report-format=json", "--report-path=-", f"--exit-code={FINDINGS_EXIT}",
        f"--timeout={args.timeout}", "--gitleaks-ignore-path", str(cwd),
    ]
    if args.revision:
        command.append("--log-opts=" + args.revision)
    result["revision"] = args.revision if args.mode == "git" else None
    config = None
    if args.config:
        config = Path(args.config).resolve(strict=True)
        command.extend(["--config", str(config)])
    elif os.environ.get("GITLEAKS_CONFIG"):
        config = Path(os.environ["GITLEAKS_CONFIG"]).resolve(strict=True)
    elif os.environ.get("GITLEAKS_CONFIG_TOML"):
        result["config"] = {"source": "GITLEAKS_CONFIG_TOML", "contents": "withheld"}
    elif target.is_dir() and (target / ".gitleaks.toml").is_file():
        config = target / ".gitleaks.toml"
    if config:
        result["config"] = file_identity(config)
    result.setdefault("config", {"source": "built-in rules for this scanner version"})
    result["baseline"] = None
    if args.baseline:
        baseline = Path(args.baseline).resolve(strict=True)
        # Gitleaks can log a bad baseline and continue. Reject it before scanning.
        records = json.loads(baseline.read_text())
        if not isinstance(records, list) or not all(isinstance(row, dict) for row in records):
            raise ValueError("Baseline must be a Gitleaks JSON findings array.")
        result["baseline"] = file_identity(baseline)
        command.extend(["--baseline-path", str(baseline)])
    result["coverage"] = {
        "ignore_file": file_identity(cwd / ".gitleaksignore") if (cwd / ".gitleaksignore").is_file() else None,
        "limits": [
            "Configuration allowlists, ignore entries, inline suppressions, and scanner defaults apply.",
            "Skipped files and suppressed matches are not enumerated by this runner.",
            "No credential validation or revocation is performed.",
        ],
    }
    completed = run(command, cwd=cwd, timeout=args.timeout + 5)
    result["scanner_exit_code"] = completed.returncode
    if completed.returncode not in (0, FINDINGS_EXIT):
        result["error"] = "Gitleaks failed; diagnostics withheld because they can contain secrets."
        return result, 2
    findings = json.loads(completed.stdout)
    if not isinstance(findings, list):
        raise ValueError("Gitleaks did not return a JSON findings array.")
    for finding in findings:
        if not isinstance(finding, dict) or not isinstance(finding.get("File"), str) or not isinstance(finding.get("RuleID"), str):
            raise ValueError("Gitleaks returned an unsupported finding record.")
        # Allowlist fields instead of trusting redaction of source excerpts or
        # forwarding arbitrary fields from a future scanner version.
        location = {"file": finding["File"], "rule_id": finding["RuleID"]}
        for source, dest in [("StartLine", "start_line"), ("EndLine", "end_line")]:
            if type(finding.get(source)) is not int:
                raise ValueError("Gitleaks returned an invalid finding location.")
            location[dest] = finding[source]
        commit = finding.get("Commit")
        if commit:
            if not isinstance(commit, str) or not re.fullmatch(r"[0-9a-fA-F]{40,64}", commit):
                raise ValueError("Gitleaks returned an invalid commit identifier.")
            location["commit"] = commit
        result["findings"].append(location)
    if bool(findings) != (completed.returncode == FINDINGS_EXIT):
        raise ValueError("Gitleaks exit status and findings disagree.")
    # Keep scanner warnings visible as a coverage limit without echoing messages.
    result["coverage"]["scanner_warnings"] = any(
        re.search(r"\b(?:WRN|WARN|WARNING|ERR|ERROR|FTL|FATAL)\b|partial scan", line)
        and not re.search(r"\bWRN leaks found: \d+\s*$", line)
        for line in completed.stderr.splitlines()
    )
    result["status"] = "findings" if findings else "no_findings"
    return result, 1 if findings else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=["dir", "git"], required=True)
    parser.add_argument("--target", required=True)
    parser.add_argument("--revision", help="One Git revision or range; omitted means local history.")
    parser.add_argument("--config", help="Existing Gitleaks configuration; never created or changed.")
    parser.add_argument("--baseline", help="Existing approved Gitleaks baseline; never created or changed.")
    parser.add_argument("--gitleaks", default="gitleaks", help="Installed executable name or path.")
    parser.add_argument("--timeout", type=int, default=300)
    args = parser.parse_args()
    if args.timeout < 1:
        parser.error("timeout must be positive")
    try:
        result, code = scan(args)
    except (OSError, ValueError, subprocess.SubprocessError):
        # Scanner output, config parse errors, and exception strings can contain
        # credentials. None belongs in the agent's context.
        result, code = {"scanner": "gitleaks", "status": "error", "error": "Scan could not complete; check target, configuration, baseline, tool compatibility, and timeout.", "findings": []}, 2
    print(json.dumps(result, indent=2))
    return code


if __name__ == "__main__":
    sys.exit(main())
