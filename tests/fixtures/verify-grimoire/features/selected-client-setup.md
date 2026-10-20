# Selected-client setup

A user can configure Pi without changing other clients. Setup installs the
authority policy, links every collection skill, and converts the commit prompt.

## Sub-features

- `pi-instructions` checks the generated authority instructions.
- `pi-skills` checks source targets for installed skill links.
- `pi-prompt` checks that the converted commit prompt exists.
- `selection` checks that Claude and Codex configuration stays absent.

## How to get to it (user POV)

Run `./setup.sh --only=pi none` from the checkout. The helper runs that exact
entry point with an isolated home and a stub client-discovery executable.

## Driving it with control.py

Preconditions: launch and doctor have succeeded with the same arguments.

```bash
python3 tests/fixtures/verify-grimoire/scripts/control.py drive --source . --state /tmp/grimoire-pilot-state --evidence /tmp/grimoire-pilot-evidence
```

The command must exit successfully and produce `proof.json` alongside stdout,
stderr, and the command record. The proof names the verified artifacts and
the stubbed external boundary.

## Gotchas

- Keep evidence outside the state directory.
- Use the same source, state, and evidence paths for every command.
- This fixture establishes installer behavior, not live client compatibility.
- Cleanup removes the test home, so inspect installed files before cleanup;
  the command records and proof remain afterward.
