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

# Review-tool installation is opt-in, and an explicit failed install must not
# report success.
ln -s /bin/false "$FAKE_BIN/uv"
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-review-tools --only=opencode none >"$TEST_ROOT/review-failed.out" 2>&1; then
  echo "setup smoke test failed: a failed reviewer-tool install reported success" >&2
  exit 1
fi
grep -Fq "Failed to install reviewer package 'semgrep==" "$TEST_ROOT/review-failed.out"
unlink "$FAKE_BIN/uv"

# Successful review-tool installation uses isolated uv tools and Go's supported
# govulncheck install command. The fakes materialize executable commands so the
# setup script's post-install capability checks still run.
REVIEW_INSTALL_LOG="$TEST_ROOT/review-install.log"
export REVIEW_INSTALL_LOG
# The single-quoted lines are literal source for the generated fixtures.
# shellcheck disable=SC2016
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'printf "uv %s\n" "$*" >>"$REVIEW_INSTALL_LOG"' \
  'package="${*: -1}"' \
  'command_name="${package%%==*}"' \
  'mkdir -p "${UV_TOOL_BIN_DIR:?}"' \
  'printf "%s\n" "#!/usr/bin/env bash" "exit 0" >"$UV_TOOL_BIN_DIR/$command_name"' \
  'chmod +x "$UV_TOOL_BIN_DIR/$command_name"' >"$FAKE_BIN/uv"
chmod +x "$FAKE_BIN/uv"

# shellcheck disable=SC2016
printf '%s\n' \
  '#!/usr/bin/env bash' \
  'printf "go %s\n" "$*" >>"$REVIEW_INSTALL_LOG"' \
  'test "${1-}" = install' \
  'mkdir -p "${GOBIN:?}"' \
  'printf "%s\n" "#!/usr/bin/env bash" "exit 0" >"$GOBIN/govulncheck"' \
  'chmod +x "$GOBIN/govulncheck"' >"$FAKE_BIN/go"
chmod +x "$FAKE_BIN/go"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-review-tools --only=opencode none >"$TEST_ROOT/review-install.out" 2>&1

grep -Fq 'uv tool install --upgrade semgrep==1.174.0' "$REVIEW_INSTALL_LOG"
grep -Fq 'uv tool install --upgrade ruff==0.16.4' "$REVIEW_INSTALL_LOG"
grep -Fq 'uv tool install --upgrade bandit==1.9.4' "$REVIEW_INSTALL_LOG"
grep -Fq 'go install golang.org/x/vuln/cmd/govulncheck@v1.7.0' "$REVIEW_INSTALL_LOG"
grep -Fq 'Installed Semgrep, Ruff, and Bandit' "$TEST_ROOT/review-install.out"
grep -Fq 'ESLint remains project-local' "$TEST_ROOT/review-install.out"
test -x "$FAKE_HOME/.local/bin/semgrep"
test -x "$FAKE_HOME/.local/bin/ruff"
test -x "$FAKE_HOME/.local/bin/bandit"
test -x "$FAKE_HOME/.local/bin/govulncheck"

PARANOID_REVIEWER="$PROJECT_ROOT/agents/paranoid-reviewer.md"
grep -Fq 'A failure or unavailable tool in one phase does not prevent later phases' "$PARANOID_REVIEWER"
grep -Fq 'measured cyclomatic complexity above 10' "$PARANOID_REVIEWER"
if grep -Fqi 'osv' "$PARANOID_REVIEWER"; then
  echo "setup smoke test failed: paranoid-reviewer still depends on OSV" >&2
  exit 1
fi

grep -Fq 'machine-level tooling' "$PROJECT_ROOT/README.md"
grep -Fq 'does not run Beads' "$PROJECT_ROOT/README.md"
grep -Fq 'bd init --non-interactive --quiet' "$PROJECT_ROOT/README.md"
grep -Fq './setup.sh --install-review-tools none' "$PROJECT_ROOT/README.md"
if grep -Eq '^bd setup (claude|codex|gemini|opencode)' "$PROJECT_ROOT/README.md"; then
  echo "setup smoke test failed: README still prescribes project-local Beads recipes" >&2
  exit 1
fi

echo "setup smoke: passed"
