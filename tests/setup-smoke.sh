#!/usr/bin/env bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d /tmp/agents-grimoire-setup.XXXXXX)"
trap 'rm -rf "$TEST_ROOT"' EXIT

FAKE_BIN="$TEST_ROOT/bin"
FAKE_HOME="$TEST_ROOT/home"
mkdir -p "$FAKE_BIN" "$FAKE_HOME"
mkdir -p "$FAKE_HOME/.claude"
: >"$FAKE_HOME/.claude/CLAUDE.md"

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
CLAUDE_WRAPPER="$FAKE_HOME/.claude/CLAUDE.md"
test -f "$CLAUDE_WRAPPER"
test ! -L "$CLAUDE_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed Claude instructions -->' "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/claude/skill-loading.md" "$CLAUDE_WRAPPER"
if grep -Fq "$PROJECT_ROOT/souls/" "$CLAUDE_WRAPPER"; then
  echo "setup smoke test failed: 'none' selected a Claude soul" >&2
  exit 1
fi
OPENCODE_WRAPPER="$FAKE_HOME/.config/opencode/AGENTS.md"
test -f "$OPENCODE_WRAPPER"
test ! -L "$OPENCODE_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed OpenCode instructions -->' "$OPENCODE_WRAPPER"
if grep -Fq "$PROJECT_ROOT/souls/" "$OPENCODE_WRAPPER"; then
  echo "setup smoke test failed: 'none' selected an OpenCode soul" >&2
  exit 1
fi

for skill_name in strand-weaver api-design deployment-patterns; do
  EXPECTED_LINKS=(
    "$FAKE_HOME/.claude/skills/$skill_name"
    "$FAKE_HOME/.agents/skills/$skill_name"
    "$FAKE_HOME/.config/opencode/skills/$skill_name"
    "$FAKE_HOME/.gemini/skills/$skill_name"
    "$FAKE_HOME/.gemini/antigravity/skills/$skill_name"
    "$FAKE_HOME/.gemini/antigravity-cli/skills/$skill_name"
  )

  for link_path in "${EXPECTED_LINKS[@]}"; do
    test -L "$link_path" || {
      echo "setup smoke test failed: missing $link_path" >&2
      exit 1
    }
    test "$(readlink "$link_path")" = "$PROJECT_ROOT/skills/$skill_name" || {
      echo "setup smoke test failed: wrong target for $link_path" >&2
      exit 1
    }
  done
done

# A dangling instruction link does not establish ownership of its directory.
# Preserve regular files, hidden files, and unrelated links during pruning.
RETIRED_AGENT="$FAKE_HOME/.gemini/antigravity/agents/retired-agent"
EMPTY_AGENT="$FAKE_HOME/.gemini/antigravity/agents/empty-agent"
mkdir -p "$RETIRED_AGENT" "$EMPTY_AGENT"
ln -s "$PROJECT_ROOT/agents/retired-agent.md" "$RETIRED_AGENT/retired-agent.md"
ln -s "$PROJECT_ROOT/agents/empty-agent.md" "$EMPTY_AGENT/empty-agent.md"
printf '%s\n' '{"personal": true}' >"$RETIRED_AGENT/agent.json"
printf '%s\n' 'personal notes' >"$RETIRED_AGENT/.notes"
ln -s "$TEST_ROOT/unrelated-missing-file" "$RETIRED_AGENT/personal-link"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=antigravity none >"$TEST_ROOT/prune-agent.out" 2>&1
test ! -L "$RETIRED_AGENT/retired-agent.md"
test ! -d "$EMPTY_AGENT"
grep -Fqx '{"personal": true}' "$RETIRED_AGENT/agent.json"
grep -Fqx 'personal notes' "$RETIRED_AGENT/.notes"
test "$(readlink "$RETIRED_AGENT/personal-link")" = "$TEST_ROOT/unrelated-missing-file"
grep -Fq "Preserved remaining agent files for manual cleanup: $RETIRED_AGENT" "$TEST_ROOT/prune-agent.out"

# Cleanup must honor both --only and --skip, including Antigravity's alias and
# its shared Gemini skill path. Unselected stale links must survive.
STALE_SKILL_DIRS=(
  "$FAKE_HOME/.claude/skills"
  "$FAKE_HOME/.agents/skills"
  "$FAKE_HOME/.config/opencode/skills"
  "$FAKE_HOME/.gemini/skills"
  "$FAKE_HOME/.gemini/antigravity/skills"
  "$FAKE_HOME/.gemini/antigravity-cli/skills"
)
for skill_dir in "${STALE_SKILL_DIRS[@]}"; do
  ln -s "$PROJECT_ROOT/skills/retired-skill" "$skill_dir/retired-skill"
done
ln -s "$PROJECT_ROOT/commands/retired-command.toml" "$FAKE_HOME/.gemini/commands/retired-command.toml"
ln -s "$PROJECT_ROOT/agents/retired-agent.md" "$RETIRED_AGENT/retired-agent.md"
ln -s "$PROJECT_ROOT/skills/unslop" "$FAKE_HOME/.claude/skills/old-unslop-name"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/prune-only.out" 2>&1
test ! -L "$FAKE_HOME/.claude/skills/retired-skill"
test ! -L "$FAKE_HOME/.claude/skills/old-unslop-name"
for skill_dir in "${STALE_SKILL_DIRS[@]:1}"; do
  test -L "$skill_dir/retired-skill"
done
test -L "$FAKE_HOME/.gemini/commands/retired-command.toml"
test -L "$RETIRED_AGENT/retired-agent.md"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --skip=gemini,antigravity none >"$TEST_ROOT/prune-skip.out" 2>&1
test ! -L "$FAKE_HOME/.agents/skills/retired-skill"
test ! -L "$FAKE_HOME/.config/opencode/skills/retired-skill"
for skill_dir in "${STALE_SKILL_DIRS[@]:3}"; do
  test -L "$skill_dir/retired-skill"
done
test -L "$FAKE_HOME/.gemini/commands/retired-command.toml"
test -L "$RETIRED_AGENT/retired-agent.md"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/prune-agy.out" 2>&1
for skill_dir in "${STALE_SKILL_DIRS[@]:3}"; do
  test ! -L "$skill_dir/retired-skill"
done
test ! -L "$RETIRED_AGENT/retired-agent.md"
test -L "$FAKE_HOME/.gemini/commands/retired-command.toml"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=gemini none >"$TEST_ROOT/prune-gemini.out" 2>&1
test ! -L "$FAKE_HOME/.gemini/commands/retired-command.toml"

# Every direct skill-link destination must preserve real directories and files
# without nesting a link or claiming an unqualified successful installation.
for skill_dir in "${STALE_SKILL_DIRS[@]}"; do
  unlink "$skill_dir/unslop"
  mkdir "$skill_dir/unslop"
  printf '%s\n' 'personal skill' >"$skill_dir/unslop/SKILL.md"
  unlink "$skill_dir/tdd"
  printf '%s\n' 'personal file' >"$skill_dir/tdd"
  # Ordinary symlinks must still refresh, including dangling ones.
  ln -sfn "$TEST_ROOT/missing-old-strand" "$skill_dir/strand-weaver"
done
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" none >"$TEST_ROOT/skill-collisions.out" 2>&1
for skill_dir in "${STALE_SKILL_DIRS[@]}"; do
  test ! -L "$skill_dir/unslop"
  test ! -e "$skill_dir/unslop/unslop"
  test ! -L "$skill_dir/unslop/unslop"
  grep -Fqx 'personal skill' "$skill_dir/unslop/SKILL.md"
  grep -Fqx 'personal file' "$skill_dir/tdd"
  grep -Fq "Skill not linked; preserving existing path: $skill_dir/unslop" "$TEST_ROOT/skill-collisions.out"
  grep -Fq "Skill not linked; preserving existing path: $skill_dir/tdd" "$TEST_ROOT/skill-collisions.out"
  test "$(readlink "$skill_dir/strand-weaver")" = "$PROJECT_ROOT/skills/strand-weaver"
done
grep -Fq 'Setup complete with warnings: 12 skill links skipped' "$TEST_ROOT/skill-collisions.out"
if grep -Fq 'Setup complete!' "$TEST_ROOT/skill-collisions.out"; then
  echo "setup smoke test failed: skill collisions reported unqualified success" >&2
  exit 1
fi

# Claude needs fresh skill instructions on every turn, but its native skill
# loader keeps an invoked SKILL.md in the session. Activating a soul therefore
# replaces the old direct soul link with a small Claude-only import wrapper.
ln -sfn "$PROJECT_ROOT/souls/trace.md" "$FAKE_HOME/.claude/CLAUDE.md"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude faolan >"$TEST_ROOT/claude-activate.out" 2>&1

test -f "$CLAUDE_WRAPPER"
test ! -L "$CLAUDE_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed Claude instructions -->' "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/souls/faolan.md" "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/claude/skill-loading.md" "$CLAUDE_WRAPPER"
grep -Fq 'For a file-backed skill, read' "$PROJECT_ROOT/claude/skill-loading.md"
grep -Fq 'same skill earlier in this session' "$PROJECT_ROOT/claude/skill-loading.md"
grep -Fq 'plugin-name:skill-name' "$PROJECT_ROOT/claude/skill-loading.md"
grep -Fq '~/.claude/plugins/installed_plugins.json' "$PROJECT_ROOT/claude/skill-loading.md"
grep -Fq '`installPath`' "$PROJECT_ROOT/claude/skill-loading.md"
grep -Fq 'not a same-named marketplace checkout' "$PROJECT_ROOT/claude/skill-loading.md"
grep -Fq 'Do not classify a skill by its name' "$PROJECT_ROOT/claude/skill-loading.md"
grep -Fq 'runtime-provided skill' "$PROJECT_ROOT/claude/skill-loading.md"
grep -Fq 'file that does not exist' "$PROJECT_ROOT/claude/skill-loading.md"
if grep -Eq '`/[[:alnum:]-]+`' "$PROJECT_ROOT/claude/skill-loading.md"; then
  echo "setup smoke test failed: Claude skill policy hardcodes bundled skill names" >&2
  exit 1
fi
test "$(readlink "$FAKE_HOME/.agents/AGENTS.md")" = "$PROJECT_ROOT/souls/faolan.md"

# Leaving the soul unchanged must also leave the generated wrapper intact.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/claude-none.out" 2>&1
grep -Fqx "@$PROJECT_ROOT/souls/faolan.md" "$CLAUDE_WRAPPER"

# Disconnect removes the managed wrapper and the shared soul link. It does not
# treat an unrelated regular CLAUDE.md as project-owned configuration.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude disconnect >"$TEST_ROOT/claude-disconnect.out" 2>&1
test ! -e "$CLAUDE_WRAPPER"
test ! -e "$FAKE_HOME/.agents/AGENTS.md"
printf '%s\n' '# Personal Claude instructions' >"$CLAUDE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/claude-unmanaged.out" 2>&1
grep -Fqx '# Personal Claude instructions' "$CLAUDE_WRAPPER"
grep -Fq "Add this import to enable per-turn skill reads: @$PROJECT_ROOT/claude/skill-loading.md" \
  "$TEST_ROOT/claude-unmanaged.out"

# An empty symlink may point to a file that another tool owns. Preserve the
# symlink and its target even though the resolved file is empty.
EMPTY_CLAUDE_TARGET="$TEST_ROOT/personal-empty-claude.md"
: >"$EMPTY_CLAUDE_TARGET"
ln -sfn "$EMPTY_CLAUDE_TARGET" "$CLAUDE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/claude-empty-symlink.out" 2>&1
test -L "$CLAUDE_WRAPPER"
test "$(readlink "$CLAUDE_WRAPPER")" = "$EMPTY_CLAUDE_TARGET"
test ! -s "$EMPTY_CLAUDE_TARGET"
grep -Fq "Add this import to enable per-turn skill reads: @$PROJECT_ROOT/claude/skill-loading.md" \
  "$TEST_ROOT/claude-empty-symlink.out"

# Disconnect also recognizes the direct Claude soul links created by older
# versions of setup.
ln -sfn "$PROJECT_ROOT/souls/trace.md" "$CLAUDE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude disconnect >"$TEST_ROOT/claude-legacy-disconnect.out" 2>&1
test ! -e "$CLAUDE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude disconnect >"$TEST_ROOT/claude-empty-disconnect.out" 2>&1
test ! -e "$CLAUDE_WRAPPER"

# OpenCode needs its own global file even without a soul. Otherwise it falls
# back to ~/.claude/CLAUDE.md and sees Claude-only imports. Setup owns only its
# marker file and direct links to this repository's souls.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode disconnect >"$TEST_ROOT/opencode-wrapper-disconnect.out" 2>&1
test ! -e "$OPENCODE_WRAPPER"

# A Claude-only rerun must not recreate OpenCode configuration.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/claude-only-none.out" 2>&1
test ! -e "$OPENCODE_WRAPPER"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/opencode-wrapper-create.out" 2>&1
test -f "$OPENCODE_WRAPPER"
test ! -L "$OPENCODE_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed OpenCode instructions -->' "$OPENCODE_WRAPPER"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode faolan >"$TEST_ROOT/opencode-activate.out" 2>&1
test -L "$OPENCODE_WRAPPER"
test "$(readlink "$OPENCODE_WRAPPER")" = "$PROJECT_ROOT/souls/faolan.md"

# Leaving the soul unchanged must also leave the direct soul link intact.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/opencode-none.out" 2>&1
test -L "$OPENCODE_WRAPPER"
test "$(readlink "$OPENCODE_WRAPPER")" = "$PROJECT_ROOT/souls/faolan.md"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode disconnect >"$TEST_ROOT/opencode-soul-disconnect.out" 2>&1
test ! -e "$OPENCODE_WRAPPER"

printf '%s\n' '# Personal OpenCode instructions' >"$OPENCODE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/opencode-unmanaged.out" 2>&1
grep -Fqx '# Personal OpenCode instructions' "$OPENCODE_WRAPPER"

EMPTY_OPENCODE_TARGET="$TEST_ROOT/personal-empty-opencode.md"
: >"$EMPTY_OPENCODE_TARGET"
ln -sfn "$EMPTY_OPENCODE_TARGET" "$OPENCODE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/opencode-empty-symlink.out" 2>&1
test -L "$OPENCODE_WRAPPER"
test "$(readlink "$OPENCODE_WRAPPER")" = "$EMPTY_OPENCODE_TARGET"
test ! -s "$EMPTY_OPENCODE_TARGET"

rm "$OPENCODE_WRAPPER"
: >"$OPENCODE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/opencode-empty-file.out" 2>&1
test -f "$OPENCODE_WRAPPER"
test ! -L "$OPENCODE_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed OpenCode instructions -->' "$OPENCODE_WRAPPER"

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
grep -Fq 'compatibility fallback from loading' "$PROJECT_ROOT/README.md"
if grep -Eq '^bd setup (claude|codex|gemini|opencode)' "$PROJECT_ROOT/README.md"; then
  echo "setup smoke test failed: README still prescribes project-local Beads recipes" >&2
  exit 1
fi

echo "setup smoke: passed"
