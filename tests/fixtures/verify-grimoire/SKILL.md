---
name: verify-grimoire
description: Verify Grimoire's selected-client setup in an isolated home. Use when checking instruction, skill-link, or command installation changes.
---

# Verify Grimoire setup

This pilot drives the real setup script. It uses a stub Pi executable only at
the external client-discovery boundary. It verifies generated files and links;
it does not prove that a real Pi model loads or follows those instructions.

## Launch

From the Grimoire checkout, choose a fresh state directory and a separate
evidence directory. Invoke the helper with `--source` pointing at this checkout:

```bash
python3 tests/fixtures/verify-grimoire/scripts/control.py launch --source . --state /tmp/grimoire-pilot-state --evidence /tmp/grimoire-pilot-evidence
```

The helper creates an isolated home and client-discovery executable. It starts
no persistent service and installs no packages. Use unique directory names for
concurrent runs. An existing state directory is rejected.

## Doctor

```bash
python3 tests/fixtures/verify-grimoire/scripts/control.py doctor --source . --state /tmp/grimoire-pilot-state --evidence /tmp/grimoire-pilot-evidence
```

The check verifies the source script, fixture executables, and the ownership
marker. Run it before driving and after any unexpected result.

## Drive

Read the [feature index](features/README.md), then follow
[selected-client setup](features/selected-client-setup.md).

## Evidence

The evidence directory receives the command, stdout, stderr, exit code, and
`proof.json` describing verified installed artifacts. It is outside instance
state and survives cleanup. Failed setup output is retained too.

## Cleanup

```bash
python3 tests/fixtures/verify-grimoire/scripts/control.py cleanup --source . --state /tmp/grimoire-pilot-state --evidence /tmp/grimoire-pilot-evidence
```

The helper removes only its marked state directory. Confirm that `proof.json`
still exists in the evidence directory. Run cleanup after failed drives too.

## Helpers

`scripts/control.py` implements the four commands above. Run it with `--help`
for arguments. The automated pilot copies this complete skill to a disposable
project-local skill directory before running its helper.
