#!/usr/bin/env bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d /tmp/agents-grimoire-setup.XXXXXX)"
trap 'rm -rf "$TEST_ROOT"' EXIT

FAKE_BIN="$TEST_ROOT/bin"
FAKE_HOME="$TEST_ROOT/home"
mkdir -p "$FAKE_BIN" "$FAKE_HOME"

for cli in gemini claude agy codex opencode; do
  ln -s /bin/true "$FAKE_BIN/$cli"
done

# A default setup must not call npm. If it does, /bin/false makes the test fail.
ln -s /bin/false "$FAKE_BIN/npm"

SETUP_OUTPUT="$TEST_ROOT/setup.out"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" none >"$SETUP_OUTPUT" 2>&1

grep -Fq 'Optional: Beads is not installed' "$SETUP_OUTPUT"
grep -Fq 'Setup complete!' "$SETUP_OUTPUT"
test ! -e "$FAKE_HOME/.beads"

EXPECTED_LINKS=(
  "$FAKE_HOME/.claude/skills/strand-weaver"
  "$FAKE_HOME/.agents/skills/strand-weaver"
  "$FAKE_HOME/.config/opencode/skills/strand-weaver"
  "$FAKE_HOME/.gemini/skills/strand-weaver"
  "$FAKE_HOME/.gemini/antigravity/skills/strand-weaver"
  "$FAKE_HOME/.gemini/antigravity-cli/skills/strand-weaver"
)

for link_path in "${EXPECTED_LINKS[@]}"; do
  test -L "$link_path" || {
    echo "setup smoke test failed: missing $link_path" >&2
    exit 1
  }
  test "$(readlink "$link_path")" = "$PROJECT_ROOT/skills/strand-weaver" || {
    echo "setup smoke test failed: wrong target for $link_path" >&2
    exit 1
  }
done

# The explicit flag must be the only path that attempts the global npm install.
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-beads none >"$TEST_ROOT/install.out" 2>&1; then
  echo "setup smoke test failed: a failed explicit Beads install reported success" >&2
  exit 1
fi
grep -Fq 'Installing or updating the optional Beads CLI (explicitly requested)' "$TEST_ROOT/install.out"
grep -Fq 'Failed to install Beads' "$TEST_ROOT/install.out"

# A successful npm exit is not success unless the resolved bd passes the
# capability check. This fake accepts `version` and every `help <topic>` call,
# but rejects actual subcommand invocations; the old check would accept it.
unlink "$FAKE_BIN/npm"
ln -s /bin/true "$FAKE_BIN/npm"
# The parameter expression is literal source for the generated fixture.
# shellcheck disable=SC2016
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'case "${1-}" in' \
  'version) echo "bd version incompatible"; exit 0 ;;' \
  'help) exit 0 ;;' \
  '*) exit 1 ;;' \
  'esac' >"$FAKE_BIN/bd"
chmod +x "$FAKE_BIN/bd"
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-beads none >"$TEST_ROOT/incompatible.out" 2>&1; then
  echo "setup smoke test failed: an incompatible post-install bd reported success" >&2
  exit 1
fi
grep -Fq "'bd' is still incompatible or unhealthy in PATH" "$TEST_ROOT/incompatible.out"

grep -Fq 'machine-level tooling' "$PROJECT_ROOT/README.md"
grep -Fq 'does not run Beads' "$PROJECT_ROOT/README.md"
grep -Fq 'bd init --non-interactive --quiet' "$PROJECT_ROOT/README.md"
if grep -Eq '^bd setup (claude|codex|gemini|opencode)' "$PROJECT_ROOT/README.md"; then
  echo "setup smoke test failed: README still prescribes project-local Beads recipes" >&2
  exit 1
fi

echo "setup smoke: passed"
