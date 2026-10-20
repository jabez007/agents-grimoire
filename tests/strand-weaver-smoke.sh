#!/usr/bin/env bash

set -euo pipefail

# Live checks use a fresh home without the user's saved metrics opt-out.
export BD_DISABLE_METRICS=true

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STRAND_SKILL="$PROJECT_ROOT/skills/strand-weaver/SKILL.md"
HANDOFF_SKILL="$PROJECT_ROOT/skills/agent-handoff/SKILL.md"
STRATEGIC_PLANNER="$PROJECT_ROOT/agents/strategic-planner.md"
TECHNICAL_ARCHITECT="$PROJECT_ROOT/agents/technical-architect.md"

fail() {
  echo "strand-weaver smoke test failed: $*" >&2
  exit 1
}

require_text() {
  local text="$1" file="$2"
  grep -Fq -- "$text" "$file" || fail "missing '$text' in $file"
}

reject_text() {
  local text="$1" file="$2"
  if grep -Fq -- "$text" "$file"; then
    fail "obsolete directive '$text' remains in $file"
  fi
}

require_text 'bd where' "$STRAND_SKILL"
require_text 'bd prime' "$STRAND_SKILL"
# The backticks are literal Markdown from the skill, not shell syntax.
# shellcheck disable=SC2016
require_text 'distinct `BEADS_ACTOR`' "$STRAND_SKILL"
require_text '--append-notes' "$STRAND_SKILL"
require_text 'explicitly authorized' "$STRAND_SKILL"
require_text 'Adoption offer for complex work' "$STRAND_SKILL"
require_text 'offer Beads once' "$STRAND_SKILL"
require_text 'default is **no adoption**' "$STRAND_SKILL"
require_text 'Do not ask again in the same session' "$STRAND_SKILL"
require_text 'bd init --non-interactive --quiet' "$STRAND_SKILL"
require_text 'bd update <id> --append-notes' "$HANDOFF_SKILL"
# Without Beads, the architect owns the only plan and records decisions as ADRs.
# The backticks are literal Markdown from the agent definitions.
# shellcheck disable=SC2016
require_text 'otherwise the PRD lists its workstreams in order for `technical-architect` to plan' "$STRATEGIC_PLANNER"
# shellcheck disable=SC2016
require_text 'otherwise `plan.md` contains every step with its dependencies' "$TECHNICAL_ARCHITECT"
# shellcheck disable=SC2016
require_text 'Read the project'"'"'s existing domain glossary and ADRs before designing.' "$TECHNICAL_ARCHITECT"
# shellcheck disable=SC2016
require_text 'Never keep `plan.md` alongside an active Beads ledger.' "$TECHNICAL_ARCHITECT"
require_text '  - Depends on: P1, P2' "$TECHNICAL_ARCHITECT"
reject_text 'equivalent ordered implementation path' "$TECHNICAL_ARCHITECT"
reject_text 'put equivalent actionable steps in the PRD' "$STRATEGIC_PLANNER"

reject_text 'bd sync' "$STRAND_SKILL"
reject_text 'bd init --contributor' "$STRAND_SKILL"
reject_text 'bd bead' "$HANDOFF_SKILL"

if ! command -v bd &>/dev/null; then
  echo "strand-weaver smoke: static contract passed; dynamic Beads checks skipped (bd not installed)"
  exit 0
fi

TEST_ROOT="$(mktemp -d /tmp/strand-weaver-smoke.XXXXXX)"
trap 'rm -rf "$TEST_ROOT"' EXIT
TEST_HOME="$TEST_ROOT/home"
mkdir -p "$TEST_HOME"
export HOME="$TEST_HOME"
export XDG_CONFIG_HOME="$TEST_HOME/.config"
unset BEADS_DIR
export BEADS_DIR="$TEST_ROOT/.beads"

cd "$TEST_ROOT"
git init -q
git config user.name strand-smoke
git config user.email strand-smoke@example.invalid
bd init --non-interactive --quiet --skip-agents --skip-hooks --prefix swsmoke >/dev/null
bd prime >/dev/null

CLAIM_ID="$(bd create "Claim coordination" --description "Verify unique actors" --silent)"
BEADS_ACTOR=strand-agent-a bd update "$CLAIM_ID" --claim --json >/dev/null
if BEADS_ACTOR=strand-agent-b bd update "$CLAIM_ID" --claim --json >/dev/null 2>&1; then
  fail "a distinct actor could claim an issue already owned by another actor"
fi

NOTES_ID="$(bd create "Context preservation" --description "Original scope and acceptance" --silent)"
bd update "$NOTES_ID" --append-notes "Verified progress note" --json >/dev/null
ISSUE_JSON="$(bd show "$NOTES_ID" --json)"
case "$ISSUE_JSON" in
*"Original scope and acceptance"*"Verified progress note"*) ;;
*) fail "appending progress did not preserve the original description" ;;
esac

echo "strand-weaver smoke: passed"
