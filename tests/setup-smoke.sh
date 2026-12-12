#!/usr/bin/env bash

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d /tmp/agents-grimoire-setup.XXXXXX)"
trap 'rm -rf "$TEST_ROOT"' EXIT
# Setup writes to these profiles, and Poly exports PI_POLY_PROFILE. Unset, they
# resolve under the fake HOME.
unset CODEX_HOME PI_CODING_AGENT_DIR PI_POLY_PROFILE CLAUDE_CONFIG_DIR

FAKE_BIN="$TEST_ROOT/bin"
FAKE_HOME="$TEST_ROOT/home"
mkdir -p "$FAKE_BIN" "$FAKE_HOME"
# Codex setup needs the same Python 3.11+ interpreter as the verification suite.
REAL_SETUP_PYTHON="$(python3 -c 'import sys; print(sys.executable)')"
ln -s "$REAL_SETUP_PYTHON" "$FAKE_BIN/python3"
mkdir -p "$FAKE_HOME/.claude"
: >"$FAKE_HOME/.claude/CLAUDE.md"

for cli in claude agy codex opencode; do
  ln -s /bin/true "$FAKE_BIN/$cli"
done

# A default setup must not call npm. If it does, /bin/false makes the test fail.
ln -s /bin/false "$FAKE_BIN/npm"

SETUP_OUTPUT="$TEST_ROOT/setup.out"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" none >"$SETUP_OUTPUT" 2>&1

grep -Fq 'Optional: Beads is not installed' "$SETUP_OUTPUT"
grep -Fq 'Optional: Open Code Review is not installed' "$SETUP_OUTPUT"
test ! -e "$FAKE_HOME/.local/bin/gitleaks"
grep -Fq 'Setup complete!' "$SETUP_OUTPUT"
test ! -e "$FAKE_HOME/.beads"
test ! -e "$FAKE_HOME/.opencodereview"
CLAUDE_WRAPPER="$FAKE_HOME/.claude/CLAUDE.md"
test -f "$CLAUDE_WRAPPER"
test ! -L "$CLAUDE_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed Claude instructions -->' "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/instructions/baseline.md" "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/claude/skill-loading.md" "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/instructions/authority.md" "$CLAUDE_WRAPPER"
test -f "$PROJECT_ROOT/instructions/authority.md"
python3 - "$FAKE_HOME/.claude/settings.json" "$PROJECT_ROOT/skills/unslop/SKILL.md" \
  "$PROJECT_ROOT/claude/prompt-reminders.md" <<'PY'
import json
from pathlib import Path
import subprocess
import sys

settings = json.loads(Path(sys.argv[1]).read_text())
groups = settings["hooks"]["UserPromptSubmit"]
assert len(groups) == 1
command = groups[0]["hooks"][0]["command"]
result = subprocess.run(["sh", "-c", command], capture_output=True, check=True)
assert result.stdout == Path(sys.argv[2]).read_bytes() + Path(sys.argv[3]).read_bytes()
assert b"ToolSearch" in result.stdout
PY
if grep -Fq "$PROJECT_ROOT/souls/" "$CLAUDE_WRAPPER"; then
  echo "setup smoke test failed: 'none' selected a Claude soul" >&2
  exit 1
fi
# OpenCode loads the baseline and authority policy from opencode.json, and
# Codex gets a generated copy because it can't import files.
python3 - "$FAKE_HOME/.config/opencode/opencode.json" \
  "$PROJECT_ROOT/instructions/baseline.md" "$PROJECT_ROOT/instructions/authority.md" <<'PY'
import json
from pathlib import Path
import sys

config = json.loads(Path(sys.argv[1]).read_text())
assert config["instructions"] == sys.argv[2:], config
PY
CODEX_WRAPPER="$FAKE_HOME/.codex/AGENTS.md"
test -f "$CODEX_WRAPPER"
test ! -L "$CODEX_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed Codex instructions -->' "$CODEX_WRAPPER"
grep -Fqx '# Engineering baseline' "$CODEX_WRAPPER"
grep -Fqx '# Authority when instructions disagree' "$CODEX_WRAPPER"
if grep -Fq '<!-- soul: ' "$CODEX_WRAPPER"; then
  echo "setup smoke test failed: 'none' selected a Codex soul" >&2
  exit 1
fi
# Antigravity gets the same kind of copy in its own global rules file. It
# also reads ~/.gemini/GEMINI.md, so setup leaves nothing there.
AGY_WRAPPER="$FAKE_HOME/.gemini/config/AGENTS.md"
GEMINI_WRAPPER="$FAKE_HOME/.gemini/GEMINI.md"
test -f "$AGY_WRAPPER"
test ! -L "$AGY_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed Antigravity instructions -->' "$AGY_WRAPPER"
grep -Fqx '# Engineering baseline' "$AGY_WRAPPER"
grep -Fqx '# Authority when instructions disagree' "$AGY_WRAPPER"
if grep -Fq '<!-- soul: ' "$AGY_WRAPPER"; then
  echo "setup smoke test failed: 'none' selected an Antigravity soul" >&2
  exit 1
fi
test ! -e "$GEMINI_WRAPPER"

OPENCODE_WRAPPER="$FAKE_HOME/.config/opencode/AGENTS.md"
test -f "$OPENCODE_WRAPPER"
test ! -L "$OPENCODE_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed OpenCode instructions -->' "$OPENCODE_WRAPPER"
if grep -Fq "$PROJECT_ROOT/souls/" "$OPENCODE_WRAPPER"; then
  echo "setup smoke test failed: 'none' selected an OpenCode soul" >&2
  exit 1
fi

# Manifests name what an agent may do in harness-neutral capabilities, never
# one CLI's tool names. Setup maps each capability to every CLI's own tools, so
# an unknown capability would silently deny tools everywhere.
for manifest in "$PROJECT_ROOT"/agents/*.md; do
  manifest_frontmatter="$(awk '/^---$/ { section++; next } section == 1' "$manifest")"
  if grep -Eq '^tools:' <<<"$manifest_frontmatter"; then
    echo "setup smoke test failed: $manifest lists CLI tools instead of capabilities" >&2
    exit 1
  fi
  grep -Eq '^capabilities:[[:space:]]*$' <<<"$manifest_frontmatter" || {
    echo "setup smoke test failed: $manifest has no capabilities list" >&2
    exit 1
  }
  # Only the items under the capabilities key; an empty list would give the
  # agent no tool restrictions in any CLI.
  capabilities="$(awk '/^capabilities:/ { inside = 1; next } /^[^[:space:]-]/ { inside = 0 }
    inside && sub(/^[[:space:]]*-[[:space:]]*/, "")' <<<"$manifest_frontmatter")"
  [ -n "$capabilities" ] || {
    echo "setup smoke test failed: $manifest has an empty capabilities list" >&2
    exit 1
  }
  while IFS= read -r capability; do
    case "$capability" in
    shell | edit | write | web | skills | delegate | ask) ;;
    *)
      echo "setup smoke test failed: $manifest has unknown capability '$capability'" >&2
      exit 1
      ;;
    esac
  done <<<"$capabilities"
done

# Generated agents are denied the native tools their manifests withhold.
grep -Fqx 'disallowedTools: Edit, NotebookEdit, Write, WebSearch, WebFetch, Skill, Agent' \
  "$FAKE_HOME/.claude/agents/paranoid-reviewer.md"
grep -Fqx 'disallowedTools: Agent' "$FAKE_HOME/.claude/agents/vue-artisan.md"
grep -Fqx '  edit: deny' "$FAKE_HOME/.config/opencode/agents/paranoid-reviewer.md"
grep -Fqx '  task: deny' "$FAKE_HOME/.config/opencode/agents/vue-artisan.md"
if grep -Eq '^disallowedTools:.*Edit' "$FAKE_HOME/.claude/agents/strategic-planner.md" ||
  grep -Fq 'edit: deny' "$FAKE_HOME/.config/opencode/agents/strategic-planner.md"; then
  echo "setup smoke test failed: strategic-planner cannot write its PRD" >&2
  exit 1
fi

# Antigravity reads ~/.gemini/agents too, and a manifest copied there stops
# Antigravity from starting the agent. Setup installs no agents there.
GEMINI_AGENTS="$FAKE_HOME/.gemini/agents"
if [ -n "$(find "$GEMINI_AGENTS" -name '*.md' 2>/dev/null)" ]; then
  echo "setup smoke test failed: setup copied agents into $GEMINI_AGENTS" >&2
  exit 1
fi

# An Antigravity run removes copies an earlier setup made: files identical to
# a committed version of their manifest. A copy the user edited stays.
mkdir -p "$GEMINI_AGENTS"
cp "$PROJECT_ROOT/agents/journeyman.md" "$GEMINI_AGENTS/journeyman.md"
{
  cat "$PROJECT_ROOT/agents/vue-artisan.md"
  echo 'My own note.'
} >"$GEMINI_AGENTS/vue-artisan.md"
GEMINI_AGENT_COPIES=("$GEMINI_AGENTS/journeyman.md")
# A shallow clone has no older version, and an empty revision would make git
# show read the index copy. CI fetches full history, so it always checks this.
OLD_REVIEWER="$(git -C "$PROJECT_ROOT" log --format=%H -- agents/paranoid-reviewer.md 2>/dev/null | sed -n 2p)"
if [ -z "$OLD_REVIEWER" ]; then
  echo "setup smoke test: no older paranoid-reviewer in this clone; skipping the old-copy check" >&2
else
  git -C "$PROJECT_ROOT" show "$OLD_REVIEWER:agents/paranoid-reviewer.md" >"$GEMINI_AGENTS/paranoid-reviewer.md"
  if cmp -s "$GEMINI_AGENTS/paranoid-reviewer.md" "$PROJECT_ROOT/agents/paranoid-reviewer.md"; then
    echo "setup smoke test failed: the older paranoid-reviewer matches the current one" >&2
    exit 1
  fi
  GEMINI_AGENT_COPIES+=("$GEMINI_AGENTS/paranoid-reviewer.md")
fi
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=antigravity none >"$TEST_ROOT/gemini-agents.out" 2>&1
for agent_copy in "${GEMINI_AGENT_COPIES[@]}"; do
  test ! -e "$agent_copy" || {
    echo "setup smoke test failed: agent copy kept: $agent_copy" >&2
    exit 1
  }
  grep -Fq "pruned (agent copy): $agent_copy" "$TEST_ROOT/gemini-agents.out"
done
grep -Fqx 'My own note.' "$GEMINI_AGENTS/vue-artisan.md"
rm -f "$GEMINI_AGENTS/vue-artisan.md"

# When ~/.gemini/agents is this checkout's agents folder, through a link to the
# folder or to a folder above it, each manifest matches itself. Setup must not
# prune the sources. Another checkout's agents folder, reached through a linked
# ~/.gemini, holds sources too. Copies of the project stand in for the
# checkouts, so a failure deletes nothing in this one.
for linked in agents parent other; do
  linked_root="$TEST_ROOT/linked-$linked"
  sources="$linked_root/project"
  mkdir -p "$linked_root/project" "$linked_root/other" "$linked_root/home/.gemini"
  for checkout in project other; do
    git -C "$PROJECT_ROOT" ls-files -z | (cd "$PROJECT_ROOT" && tar --null -T - -cf -) |
      tar -xf - -C "$linked_root/$checkout"
  done
  rmdir "$linked_root/home/.gemini"
  case "$linked" in
  agents)
    mkdir "$linked_root/home/.gemini"
    ln -s "$linked_root/project/agents" "$linked_root/home/.gemini/agents"
    ;;
  parent) ln -s "$linked_root/project" "$linked_root/home/.gemini" ;;
  other)
    sources="$linked_root/other"
    ln -s "$sources" "$linked_root/home/.gemini"
    ;;
  esac
  HOME="$linked_root/home" PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$linked_root/project/setup.sh" --only=antigravity none >"$linked_root/setup.out" 2>&1
  for manifest in "$PROJECT_ROOT"/agents/*.md; do
    cmp -s "$manifest" "$sources/agents/$(basename "$manifest")" || {
      echo "setup smoke test failed: linked $linked pruned $(basename "$manifest")" >&2
      exit 1
    }
  done
done

# Antigravity agents are Markdown files whose tools list allows only the
# Antigravity tools of the manifest's capabilities, plus reading files.
AGY_AGENTS="$FAKE_HOME/.gemini/config/agents"
AGY_REVIEWER_TOOLS="$(awk '/^---$/ { section++; next } section == 1 && /^tools:/ { list = 1; next }
  section == 1 && list && /^  - / { print; next } section == 1 { list = 0 }' "$AGY_AGENTS/paranoid-reviewer.md")"
test "$AGY_REVIEWER_TOOLS" = "$(printf '  - %s\n' read_file list_dir grep_search find_by_name \
  run_command command_status ask_question)" || {
  echo "setup smoke test failed: wrong Antigravity tools for paranoid-reviewer:" >&2
  printf '%s\n' "$AGY_REVIEWER_TOOLS" >&2
  exit 1
}
grep -Fqx 'name: "paranoid-reviewer"' "$AGY_AGENTS/paranoid-reviewer.md"
grep -Fqx '  - write_file' "$AGY_AGENTS/journeyman.md"
grep -Fqx '  - invoke_subagent' "$AGY_AGENTS/forge-master.md"
grep -Fq '\"obviously AI\"' "$AGY_AGENTS/prose-critic.md"
if grep -Fqx '  - invoke_subagent' "$AGY_AGENTS/journeyman.md"; then
  echo "setup smoke test failed: journeyman may start subagents in Antigravity" >&2
  exit 1
fi

# Antigravity no longer reads agents/<name>/agent.json, so setup stops writing
# that layout and removes the folders an earlier run made. An agent.json that
# differs from the one setup generated stays for manual cleanup.
LEGACY_AGY_AGENTS="$FAKE_HOME/.gemini/antigravity/agents"
test ! -e "$LEGACY_AGY_AGENTS/journeyman" || {
  echo "setup smoke test failed: setup still writes $LEGACY_AGY_AGENTS" >&2
  exit 1
}
for agent_name in journeyman vue-artisan; do
  mkdir -p "$LEGACY_AGY_AGENTS/$agent_name"
  printf '{\n  "name": "%s",\n  "description": "%s",\n  "instructions": "%s.md"\n}\n' "$agent_name" \
    "$(sed -n 's/^description: //p' "$PROJECT_ROOT/agents/$agent_name.md")" "$agent_name" \
    >"$LEGACY_AGY_AGENTS/$agent_name/agent.json"
  ln -s "$PROJECT_ROOT/agents/$agent_name.md" "$LEGACY_AGY_AGENTS/$agent_name/$agent_name.md"
done
printf '%s\n' '{"edited": true}' >"$LEGACY_AGY_AGENTS/vue-artisan/agent.json"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=antigravity none >"$TEST_ROOT/legacy-agy-agents.out" 2>&1
test ! -e "$LEGACY_AGY_AGENTS/journeyman" || {
  echo "setup smoke test failed: legacy Antigravity agent kept: journeyman" >&2
  exit 1
}
test ! -L "$LEGACY_AGY_AGENTS/vue-artisan/vue-artisan.md"
grep -Fqx '{"edited": true}' "$LEGACY_AGY_AGENTS/vue-artisan/agent.json"
grep -Fq "Preserved remaining agent files for manual cleanup: $LEGACY_AGY_AGENTS/vue-artisan" \
  "$TEST_ROOT/legacy-agy-agents.out"
rm -r "$LEGACY_AGY_AGENTS/vue-artisan"

# Codex, Antigravity, OpenCode, and Pi all read ~/.agents/skills, and Claude
# Code reads only its own folder, so those are the only two skill folders.
LEGACY_SKILL_DIRS=(
  "$FAKE_HOME/.config/opencode/skills"
  "$FAKE_HOME/.gemini/antigravity/skills"
  "$FAKE_HOME/.gemini/antigravity-cli/skills"
)
for skill_name in strand-weaver api-design deployment-patterns; do
  EXPECTED_LINKS=(
    "$FAKE_HOME/.claude/skills/$skill_name"
    "$FAKE_HOME/.agents/skills/$skill_name"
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
  # Setup no longer links skills into ~/.gemini/skills for Gemini CLI or
  # Antigravity, so nothing duplicates them there.
  test ! -e "$FAKE_HOME/.gemini/skills/$skill_name"
  for skill_dir in "${LEGACY_SKILL_DIRS[@]}"; do
    test ! -e "$skill_dir/$skill_name" || {
      echo "setup smoke test failed: $skill_dir/$skill_name duplicates ~/.agents/skills" >&2
      exit 1
    }
  done
done

# Earlier runs also linked skills into each of those CLIs' own folders. A run
# for the CLI removes its folder's links into this repository's skills, stale
# ones included, and keeps everything else there.
plant_legacy_skill_links() {
  mkdir -p "$1/personal-skill"
  ln -sfn "$PROJECT_ROOT/skills/tdd" "$1/tdd"
  ln -sfn "$PROJECT_ROOT/skills/retired-skill" "$1/retired-skill"
  ln -sfn "$PROJECT_ROOT/skills/unslop" "$1/old-unslop-name"
  ln -sfn "$TEST_ROOT/elsewhere-skill" "$1/personal-link"
}
check_legacy_skill_links_removed() {
  local skill_dir="$1" output="$2"

  test ! -L "$skill_dir/tdd" && test ! -L "$skill_dir/retired-skill" &&
    test ! -L "$skill_dir/old-unslop-name" || {
    echo "setup smoke test failed: setup left its skill links in $skill_dir" >&2
    exit 1
  }
  test -d "$skill_dir/personal-skill"
  test -L "$skill_dir/personal-link"
  grep -Fq "removed (now in ~/.agents/skills): $skill_dir/tdd" "$output"
  rm -r "$skill_dir/personal-skill" "$skill_dir/personal-link"
}
for skill_dir in "${LEGACY_SKILL_DIRS[@]}"; do
  plant_legacy_skill_links "$skill_dir"
done
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/legacy-skills-opencode.out" 2>&1
check_legacy_skill_links_removed "$FAKE_HOME/.config/opencode/skills" "$TEST_ROOT/legacy-skills-opencode.out"
test -L "$FAKE_HOME/.gemini/antigravity/skills/tdd"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/legacy-skills-agy.out" 2>&1
check_legacy_skill_links_removed "$FAKE_HOME/.gemini/antigravity/skills" "$TEST_ROOT/legacy-skills-agy.out"
check_legacy_skill_links_removed "$FAKE_HOME/.gemini/antigravity-cli/skills" "$TEST_ROOT/legacy-skills-agy.out"

# A run for any one of those CLIs fills the shared folder by itself.
mv "$FAKE_HOME/.agents/skills" "$FAKE_HOME/.agents/skills.aside"
ln -s /bin/true "$FAKE_BIN/pi"
PI_SKILLS_DIR="$FAKE_HOME/.pi/agent/skills"
for shared_cli in agy opencode pi; do
  [ "$shared_cli" != pi ] || plant_legacy_skill_links "$PI_SKILLS_DIR"
  HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$PROJECT_ROOT/setup.sh" --only="$shared_cli" none >"$TEST_ROOT/shared-skills-$shared_cli.out" 2>&1
  test "$(readlink "$FAKE_HOME/.agents/skills/tdd")" = "$PROJECT_ROOT/skills/tdd" || {
    echo "setup smoke test failed: --only=$shared_cli did not fill ~/.agents/skills" >&2
    exit 1
  }
  rm -r "$FAKE_HOME/.agents/skills"
done
check_legacy_skill_links_removed "$PI_SKILLS_DIR" "$TEST_ROOT/shared-skills-pi.out"
rm "$FAKE_BIN/pi"
rm -r "$FAKE_HOME/.pi"
mv "$FAKE_HOME/.agents/skills.aside" "$FAKE_HOME/.agents/skills"

# A working legacy link stays when the shared entry is not the same skill,
# such as a personal folder that setup preserved.
OPENCODE_TDD="$FAKE_HOME/.config/opencode/skills/tdd"
mkdir -p "$(dirname "$OPENCODE_TDD")"
ln -sfn "$PROJECT_ROOT/skills/tdd" "$OPENCODE_TDD"
mv "$FAKE_HOME/.agents/skills/tdd" "$TEST_ROOT/shared-tdd.aside"
mkdir "$FAKE_HOME/.agents/skills/tdd"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/legacy-kept.out" 2>&1
test "$(readlink "$OPENCODE_TDD")" = "$PROJECT_ROOT/skills/tdd" || {
  echo "setup smoke test failed: setup removed a legacy link the shared folder does not replace" >&2
  exit 1
}
rmdir "$FAKE_HOME/.agents/skills/tdd"
mv "$TEST_ROOT/shared-tdd.aside" "$FAKE_HOME/.agents/skills/tdd"
rm "$OPENCODE_TDD"

# With PI_CODING_AGENT_DIR=~/.agents, Pi's old folder is the shared folder, and
# its links are the current ones.
PI_SHARED_HOME="$TEST_ROOT/home-pi-shared"
mkdir -p "$PI_SHARED_HOME" "$TEST_ROOT/pi-bin"
ln -s /bin/true "$TEST_ROOT/pi-bin/pi"
for run in 1 2; do
  HOME="$PI_SHARED_HOME" PI_CODING_AGENT_DIR="$PI_SHARED_HOME/.agents" \
    PATH="$TEST_ROOT/pi-bin:$FAKE_BIN:/usr/bin:/bin" \
    "$PROJECT_ROOT/setup.sh" --only=pi none >"$TEST_ROOT/pi-shared-$run.out" 2>&1
done
test "$(readlink "$PI_SHARED_HOME/.agents/skills/tdd")" = "$PROJECT_ROOT/skills/tdd" || {
  echo "setup smoke test failed: setup removed its own links from a Pi folder that is ~/.agents" >&2
  exit 1
}

# Earlier setups wrote a managed ~/.gemini/GEMINI.md. Setup removes it once
# Antigravity's own wrapper is setup's, and keeps it while the user's own
# AGENTS.md blocks that wrapper, so the soul keeps loading.
LEGACY_HOME="$TEST_ROOT/home-legacy-gemini"
plant_legacy_gemini() {
  mkdir -p "$LEGACY_HOME/.gemini/config"
  printf '%s\n' '<!-- agents-grimoire: managed Gemini instructions -->' \
    "<!-- soul: $PROJECT_ROOT/souls/kernel.md -->" 'Old soul' >"$LEGACY_HOME/.gemini/GEMINI.md"
}
run_legacy_setup() {
  HOME="$LEGACY_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$PROJECT_ROOT/setup.sh" --only=agy "$@" >"$TEST_ROOT/legacy-gemini.out" 2>&1
}
plant_legacy_gemini
echo 'my own rules' >"$LEGACY_HOME/.gemini/config/AGENTS.md"
for soul_choice in none kernel; do
  run_legacy_setup "$soul_choice"
  test -f "$LEGACY_HOME/.gemini/GEMINI.md" || {
    echo "setup smoke test failed: '$soul_choice' removed GEMINI.md while a personal AGENTS.md blocked it" >&2
    exit 1
  }
  test "$(cat "$LEGACY_HOME/.gemini/config/AGENTS.md")" = 'my own rules'
  grep -Fq "keeping $LEGACY_HOME/.gemini/GEMINI.md" "$TEST_ROOT/legacy-gemini.out"
done
rm "$LEGACY_HOME/.gemini/config/AGENTS.md"
run_legacy_setup none
test ! -e "$LEGACY_HOME/.gemini/GEMINI.md"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/kernel.md -->" "$LEGACY_HOME/.gemini/config/AGENTS.md"
# A legacy file alone is enough for the disconnect menu.
rm "$LEGACY_HOME/.gemini/config/AGENTS.md"
plant_legacy_gemini
run_legacy_setup disconnect
test ! -e "$LEGACY_HOME/.gemini/GEMINI.md" || {
  echo "setup smoke test failed: disconnect left a legacy GEMINI.md" >&2
  exit 1
}
if grep -Fq 'No project soul links are currently connected.' "$TEST_ROOT/legacy-gemini.out"; then
  echo "setup smoke test failed: disconnect did not see the legacy GEMINI.md" >&2
  exit 1
fi
# The menu's disconnect choice removes it too. 'script' gives setup a terminal.
# util-linux script takes the command as one -c string. BSD and macOS script
# take it after the transcript file, and have no --version.
run_in_terminal() {
  if script --version >/dev/null 2>&1; then
    script -qec "$(printf '%q ' "$@")" /dev/null
  else
    script -q /dev/null "$@"
  fi
}
plant_legacy_gemini
souls_count=$(find "$PROJECT_ROOT/souls" -maxdepth 1 -name '*.md' | wc -l)
printf '%s\n' "$((souls_count + 2))" | HOME="$LEGACY_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  run_in_terminal "$PROJECT_ROOT/setup.sh" --only=agy >"$TEST_ROOT/legacy-gemini-menu.out" 2>&1
grep -Fq 'Disconnect project soul links' "$TEST_ROOT/legacy-gemini-menu.out"
test ! -e "$LEGACY_HOME/.gemini/GEMINI.md" || {
  echo "setup smoke test failed: the menu's disconnect left a legacy GEMINI.md" >&2
  exit 1
}
# A soul link whose soul is gone loads nothing, so it does not replace the
# legacy file. Setup writes a working copy with the legacy soul first.
plant_legacy_gemini
ln -sfn "$PROJECT_ROOT/souls/retired-soul.md" "$LEGACY_HOME/.gemini/config/AGENTS.md"
run_legacy_setup none
test ! -L "$LEGACY_HOME/.gemini/config/AGENTS.md"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/kernel.md -->" "$LEGACY_HOME/.gemini/config/AGENTS.md" || {
  echo "setup smoke test failed: the legacy soul did not reach Antigravity's AGENTS.md" >&2
  exit 1
}
test ! -e "$LEGACY_HOME/.gemini/GEMINI.md"
# Without a legacy file, the same link becomes a copy without a soul.
ln -sfn "$PROJECT_ROOT/souls/retired-soul.md" "$LEGACY_HOME/.gemini/config/AGENTS.md"
run_legacy_setup none
test ! -L "$LEGACY_HOME/.gemini/config/AGENTS.md"
grep -Fqx '<!-- agents-grimoire: managed Antigravity instructions -->' "$LEGACY_HOME/.gemini/config/AGENTS.md"
grep -Fq 'soul no longer exists' "$TEST_ROOT/legacy-gemini.out"

# Without python3, an agy run stops before it writes anything.
NO_PY_HOME="$TEST_ROOT/home-no-python"
mkdir -p "$NO_PY_HOME" "$TEST_ROOT/no-py-bin"
ln -s /bin/true "$TEST_ROOT/no-py-bin/agy"
for tool in bash git sed awk grep head cat mkdir dirname basename readlink ln rm mv cmp mktemp find sort tr wc; do
  tool_path="$(command -v "$tool")" && ln -sf "$tool_path" "$TEST_ROOT/no-py-bin/$tool"
done
if HOME="$NO_PY_HOME" PATH="$TEST_ROOT/no-py-bin" "$PROJECT_ROOT/setup.sh" --only=agy none \
  >"$TEST_ROOT/no-python.out" 2>&1; then
  echo "setup smoke test failed: agy setup succeeded without python3" >&2
  exit 1
fi
grep -Fq 'Antigravity setup requires python3' "$TEST_ROOT/no-python.out"
test -z "$(find "$NO_PY_HOME" -mindepth 1 -print -quit)" || {
  echo "setup smoke test failed: agy setup wrote files before its python3 check" >&2
  exit 1
}

# agy before 1.5.16 reads only ~/.gemini/antigravity-cli/skills, so it keeps
# its links there and gets new ones. A link whose skill is gone is pruned.
OLD_AGY_HOME="$TEST_ROOT/home-old-agy"
mkdir -p "$OLD_AGY_HOME/.gemini/antigravity-cli/skills" "$TEST_ROOT/old-agy-bin"
printf '%s\n' '#!/bin/sh' 'echo 1.2.14' >"$TEST_ROOT/old-agy-bin/agy"
chmod +x "$TEST_ROOT/old-agy-bin/agy"
ln -s "$PROJECT_ROOT/skills/unslop" "$OLD_AGY_HOME/.gemini/antigravity-cli/skills/unslop"
ln -s "$PROJECT_ROOT/skills/retired-skill" "$OLD_AGY_HOME/.gemini/antigravity-cli/skills/retired-skill"
HOME="$OLD_AGY_HOME" PATH="$TEST_ROOT/old-agy-bin:$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/old-agy.out" 2>&1
for skill in unslop tdd; do
  test "$(readlink "$OLD_AGY_HOME/.gemini/antigravity-cli/skills/$skill")" = "$PROJECT_ROOT/skills/$skill" || {
    echo "setup smoke test failed: agy 1.2.14 lost its $skill link" >&2
    exit 1
  }
done
grep -Fq 'agy before 1.5.16 does not read ~/.agents/skills.' "$TEST_ROOT/old-agy.out"
if [ -L "$OLD_AGY_HOME/.gemini/antigravity-cli/skills/retired-skill" ]; then
  echo "setup smoke test failed: agy 1.2.14 kept a link to a retired skill" >&2
  exit 1
fi

# Codex and Antigravity have no custom commands, so each command reaches them
# as a skill only the user can start, in a folder only that CLI reads. OpenCode
# and Pi read ~/.agents/skills and already have the command, so it stays out
# of there. A personal skill of the same name stays, and a generated skill
# whose command is gone is removed.
CODEX_COMMAND_SKILLS="$FAKE_HOME/.codex/skills"
AGY_COMMAND_SKILLS="$FAKE_HOME/.gemini/antigravity-cli/skills"
mkdir -p "$CODEX_COMMAND_SKILLS/retired-command" "$AGY_COMMAND_SKILLS/commit"
printf '%s\n' '---' 'name: retired-command' '---' \
  '<!-- agents-grimoire: generated from commands/retired-command.toml -->' \
  >"$CODEX_COMMAND_SKILLS/retired-command/SKILL.md"
# A retired generated skill the user added a file to loses only setup's files.
mkdir -p "$CODEX_COMMAND_SKILLS/retired-notes/agents"
printf '%s\n' '---' 'name: retired-notes' '---' \
  '<!-- agents-grimoire: generated from commands/retired-notes.toml -->' \
  >"$CODEX_COMMAND_SKILLS/retired-notes/SKILL.md"
printf '%s\n' 'policy:' '  allow_implicit_invocation: false' \
  >"$CODEX_COMMAND_SKILLS/retired-notes/agents/openai.yaml"
echo 'my notes' >"$CODEX_COMMAND_SKILLS/retired-notes/notes.md"
# A linked agents folder is the user's, so its target keeps the policy file.
LINKED_AGENTS="$TEST_ROOT/linked-agents"
mkdir -p "$CODEX_COMMAND_SKILLS/retired-linked" "$LINKED_AGENTS"
printf '%s\n' '---' 'name: retired-linked' '---' \
  '<!-- agents-grimoire: generated from commands/retired-linked.toml -->' \
  >"$CODEX_COMMAND_SKILLS/retired-linked/SKILL.md"
printf '%s\n' 'policy:' '  allow_implicit_invocation: false' >"$LINKED_AGENTS/openai.yaml"
ln -s "$LINKED_AGENTS" "$CODEX_COMMAND_SKILLS/retired-linked/agents"
# The marker counts only right after frontmatter that opens on line 1.
mkdir -p "$CODEX_COMMAND_SKILLS/quoted-marker"
printf '%s\n' '# My skill' '---' 'name: quoted' '---' \
  '<!-- agents-grimoire: generated from commands/retired-command.toml -->' \
  >"$CODEX_COMMAND_SKILLS/quoted-marker/SKILL.md"
echo 'personal commit skill' >"$AGY_COMMAND_SKILLS/commit/SKILL.md"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex,agy none >"$TEST_ROOT/command-skills.out" 2>&1
COMMIT_SKILL="$CODEX_COMMAND_SKILLS/commit/SKILL.md"
# The same run installs the unslop prompt hook for both CLIs.
python3 - "$FAKE_HOME" "$PROJECT_ROOT/skills/unslop/SKILL.md" <<'PY'
import json
from pathlib import Path
import shlex
import sys

# Compare parsed arguments, since the installer quotes paths with spaces.
home, skill = Path(sys.argv[1]), sys.argv[2]
codex = json.loads((home / ".codex/hooks.json").read_text())["hooks"]["UserPromptSubmit"]
commands = [group["hooks"][0]["command"] for group in codex]
assert len(commands) == 1 and commands[0].endswith(" # agents-grimoire: unslop"), codex
assert shlex.split(commands[0], comments=True) == ["cat", skill], codex
agy = json.loads((home / ".gemini/config/hooks.json").read_text())
command = shlex.split(agy["agents-grimoire-unslop"]["PreInvocation"][0]["command"])
assert command[-2].endswith("shared/antigravity-prompt-hook.py") and command[-1] == skill, command
PY
grep -Fq 'review and trust the unslop prompt hook with /hooks' "$TEST_ROOT/command-skills.out"
test -f "$COMMIT_SKILL" || {
  echo "setup smoke test failed: no commit skill for Codex" >&2
  exit 1
}
grep -Fqx 'name: commit' "$COMMIT_SKILL"
grep -Fqx 'disable-model-invocation: true' "$COMMIT_SKILL"
grep -Fqx '<!-- agents-grimoire: generated from commands/commit.toml -->' "$COMMIT_SKILL"
grep -Fq 'Run `git diff --staged` and read its output.' "$COMMIT_SKILL"
if grep -Fq '!{' "$COMMIT_SKILL" || grep -Fq '{{args}}' "$COMMIT_SKILL"; then
  echo "setup smoke test failed: commit skill kept command placeholders" >&2
  exit 1
fi
grep -Fqx '  allow_implicit_invocation: false' "$CODEX_COMMAND_SKILLS/commit/agents/openai.yaml"
test ! -e "$CODEX_COMMAND_SKILLS/retired-command"
test ! -e "$CODEX_COMMAND_SKILLS/retired-notes/SKILL.md"
test ! -e "$CODEX_COMMAND_SKILLS/retired-notes/agents"
test "$(cat "$CODEX_COMMAND_SKILLS/retired-notes/notes.md")" = 'my notes' || {
  echo "setup smoke test failed: pruning a retired command skill removed the user's file" >&2
  exit 1
}
test -f "$CODEX_COMMAND_SKILLS/quoted-marker/SKILL.md" || {
  echo "setup smoke test failed: a marker outside the frontmatter claimed a personal skill" >&2
  exit 1
}
test -f "$LINKED_AGENTS/openai.yaml" || {
  echo "setup smoke test failed: pruning followed a linked agents folder" >&2
  exit 1
}
test -L "$CODEX_COMMAND_SKILLS/retired-linked/agents"
rm -r "$CODEX_COMMAND_SKILLS/retired-notes" "$CODEX_COMMAND_SKILLS/quoted-marker" \
  "$CODEX_COMMAND_SKILLS/retired-linked"
# Setup does not write a current command skill's policy through a link either.
printf '%s\n' 'my policy' >"$LINKED_AGENTS/openai.yaml"
rm -r "$CODEX_COMMAND_SKILLS/commit/agents"
ln -s "$LINKED_AGENTS" "$CODEX_COMMAND_SKILLS/commit/agents"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex none >"$TEST_ROOT/command-skills-link.out" 2>&1
test "$(cat "$LINKED_AGENTS/openai.yaml")" = 'my policy' || {
  echo "setup smoke test failed: setup wrote a command skill policy through a linked agents folder" >&2
  exit 1
}
grep -Fq "preserved existing $CODEX_COMMAND_SKILLS/commit; it holds a link" \
  "$TEST_ROOT/command-skills-link.out"
rm "$CODEX_COMMAND_SKILLS/commit/agents"
# Setup does not write through a linked SKILL.md, policy file, or agent file
# either. Each external copy differs from setup's output, so a write shows.
EXTERNAL="$TEST_ROOT/external"
mkdir -p "$EXTERNAL"
{ cat "$COMMIT_SKILL"; echo 'my line'; } >"$EXTERNAL/SKILL.md"
mv "$COMMIT_SKILL" "$TEST_ROOT/commit-SKILL.md"
ln -s "$EXTERNAL/SKILL.md" "$COMMIT_SKILL"
{ cat "$PROJECT_ROOT/agents/journeyman.md"; echo 'my line'; } >"$EXTERNAL/journeyman.md"
mkdir -p "$FAKE_HOME/.claude/agents"
rm -f "$FAKE_HOME/.claude/agents/journeyman.md"
ln -s "$EXTERNAL/journeyman.md" "$FAKE_HOME/.claude/agents/journeyman.md"
cp "$EXTERNAL/SKILL.md" "$EXTERNAL/journeyman.md" "$TEST_ROOT/"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex,claude none >"$TEST_ROOT/linked-files.out" 2>&1
for external in SKILL.md journeyman.md; do
  cmp -s "$EXTERNAL/$external" "$TEST_ROOT/$external" || {
    echo "setup smoke test failed: setup wrote through a linked $external" >&2
    exit 1
  }
done
test -L "$COMMIT_SKILL" && test -L "$FAKE_HOME/.claude/agents/journeyman.md"
grep -Fq "preserved existing $FAKE_HOME/.claude/agents/journeyman.md; it is a link" "$TEST_ROOT/linked-files.out"
rm "$COMMIT_SKILL" "$FAKE_HOME/.claude/agents/journeyman.md"
mv "$TEST_ROOT/commit-SKILL.md" "$COMMIT_SKILL"
rm -rf "$CODEX_COMMAND_SKILLS/commit/agents"
mkdir "$CODEX_COMMAND_SKILLS/commit/agents"
echo 'my policy' >"$EXTERNAL/openai.yaml"
ln -s "$EXTERNAL/openai.yaml" "$CODEX_COMMAND_SKILLS/commit/agents/openai.yaml"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex none >"$TEST_ROOT/linked-policy.out" 2>&1
test "$(cat "$EXTERNAL/openai.yaml")" = 'my policy' || {
  echo "setup smoke test failed: setup wrote through a linked openai.yaml" >&2
  exit 1
}
grep -Fq "preserved existing $CODEX_COMMAND_SKILLS/commit; it holds a link" "$TEST_ROOT/linked-policy.out"
rm "$CODEX_COMMAND_SKILLS/commit/agents/openai.yaml"
test ! -e "$FAKE_HOME/.agents/skills/commit"
test "$(cat "$AGY_COMMAND_SKILLS/commit/SKILL.md")" = 'personal commit skill'
grep -Fq "preserved existing $AGY_COMMAND_SKILLS/commit" "$TEST_ROOT/command-skills.out"
rm -r "$AGY_COMMAND_SKILLS/commit"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/command-skills-agy.out" 2>&1
cmp -s "$COMMIT_SKILL" "$AGY_COMMAND_SKILLS/commit/SKILL.md" || {
  echo "setup smoke test failed: agy and Codex commit skills differ" >&2
  exit 1
}

# Claude Code and OpenCode command files carry the same frontmatter marker as
# Pi prompts. Setup removes a marked file whose command is gone and keeps an
# unmarked one, even when its body quotes the marker.
for COMMANDS_HOME in "$FAKE_HOME/.claude/commands" "$FAKE_HOME/.config/opencode/commands"; do
  mkdir -p "$COMMANDS_HOME"
  printf '%s\n' '---' 'description: "Old"' \
    '# agents-grimoire: generated from commands/retired-command.toml' '---' 'Old' \
    >"$COMMANDS_HOME/retired-command.md"
  printf '%s\n' '---' 'description: "Mine"' '---' \
    '# agents-grimoire: generated from commands/retired-command.toml' \
    >"$COMMANDS_HOME/mine.md"
  # No frontmatter on line 1, so the marker is only quoted text.
  printf '%s\n' '# Personal prompt' 'Not YAML' \
    '# agents-grimoire: generated from commands/retired-command.toml' \
    >"$COMMANDS_HOME/no-frontmatter.md"
done
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude,opencode none >"$TEST_ROOT/command-files.out" 2>&1
for COMMANDS_HOME in "$FAKE_HOME/.claude/commands" "$FAKE_HOME/.config/opencode/commands"; do
  test ! -e "$COMMANDS_HOME/retired-command.md"
  grep -Fq "pruned (retired command): $COMMANDS_HOME/retired-command.md" "$TEST_ROOT/command-files.out"
  test -f "$COMMANDS_HOME/mine.md"
  test -f "$COMMANDS_HOME/no-frontmatter.md" || {
    echo "setup smoke test failed: a marker without frontmatter claimed $COMMANDS_HOME/no-frontmatter.md" >&2
    exit 1
  }
  # The marker sits inside the frontmatter, ahead of the closing line.
  sed -n '2,/^---$/p' "$COMMANDS_HOME/commit.md" |
    grep -Fqx '# agents-grimoire: generated from commands/commit.toml'
done

# Generated agents carry the same marker. Codex's TOML agents have it on their
# first line, and the Markdown agents inside the frontmatter. Setup removes a
# marked agent whose manifest is gone and keeps unmarked ones.
AGENT_HOMES=(
  "$FAKE_HOME/.claude/agents|.md"
  "$FAKE_HOME/.codex/agents|.toml"
  "$FAKE_HOME/.config/opencode/agents|.md"
  "$FAKE_HOME/.gemini/config/agents|.md"
)
for AGENT_HOME in "${AGENT_HOMES[@]}"; do
  AGENT_DIR="${AGENT_HOME%|*}" AGENT_SUFFIX="${AGENT_HOME#*|}"
  mkdir -p "$AGENT_DIR"
  if [ "$AGENT_SUFFIX" = .toml ]; then
    printf '%s\n' '# agents-grimoire: generated from agents/retired-marked.md' 'name = "old"' \
      >"$AGENT_DIR/retired-marked.toml"
    printf '%s\n' 'name = "mine"' '# agents-grimoire: generated from agents/retired-marked.md' \
      >"$AGENT_DIR/mine.toml"
  else
    printf '%s\n' '---' 'description: "Old"' \
      '# agents-grimoire: generated from agents/retired-marked.md' '---' 'Old' \
      >"$AGENT_DIR/retired-marked.md"
    printf '%s\n' '---' 'description: "Mine"' '---' \
      '# agents-grimoire: generated from agents/retired-marked.md' >"$AGENT_DIR/mine.md"
  fi
done
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude,codex,opencode,agy none >"$TEST_ROOT/agent-files.out" 2>&1
for AGENT_HOME in "${AGENT_HOMES[@]}"; do
  AGENT_DIR="${AGENT_HOME%|*}" AGENT_SUFFIX="${AGENT_HOME#*|}"
  test ! -e "$AGENT_DIR/retired-marked$AGENT_SUFFIX"
  grep -Fq "pruned (retired agent): $AGENT_DIR/retired-marked$AGENT_SUFFIX" "$TEST_ROOT/agent-files.out"
  test -f "$AGENT_DIR/mine$AGENT_SUFFIX"
  if [ "$AGENT_SUFFIX" = .toml ]; then
    test "$(head -n 1 "$AGENT_DIR/journeyman.toml")" = \
      '# agents-grimoire: generated from agents/journeyman.md'
  else
    sed -n '2,/^---$/p' "$AGENT_DIR/journeyman.md" |
      grep -Fqx '# agents-grimoire: generated from agents/journeyman.md'
  fi
done

# Antigravity documents ~/.gemini/config/agents for the user's own agents, and
# a working link in ~/.agents/skills may be the user's own skill. Setup keeps
# both and refreshes them once they are gone.
AGY_AGENT="$FAKE_HOME/.gemini/config/agents/journeyman.md"
SHARED_TDD="$FAKE_HOME/.agents/skills/tdd"
echo 'my journeyman' >"$AGY_AGENT"
mkdir -p "$TEST_ROOT/my-tdd"
ln -sfn "$TEST_ROOT/my-tdd" "$SHARED_TDD"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/personal-files.out" 2>&1
test "$(cat "$AGY_AGENT")" = 'my journeyman' || {
  echo "setup smoke test failed: setup overwrote a personal Antigravity agent" >&2
  exit 1
}
grep -Fq "preserving existing file: $AGY_AGENT" "$TEST_ROOT/personal-files.out"
test "$(readlink "$SHARED_TDD")" = "$TEST_ROOT/my-tdd" || {
  echo "setup smoke test failed: setup replaced a personal link in ~/.agents/skills" >&2
  exit 1
}
grep -Fq "preserving existing path: $SHARED_TDD" "$TEST_ROOT/personal-files.out"
rm "$AGY_AGENT" "$SHARED_TDD"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/personal-files-restored.out" 2>&1
grep -Fqx '# agents-grimoire: generated from agents/journeyman.md' < <(sed -n '2,/^---$/p' "$AGY_AGENT")
test "$(readlink "$SHARED_TDD")" = "$PROJECT_ROOT/skills/tdd"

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

# Setup removes the retired agents it generated for every CLI, proven its own
# by the description each one shipped with. A user's agent that reuses a
# retired name with its own description survives.
RETIRED_DESCRIPTION='Expert in system resilience and failure mode analysis for distributed systems.'
RETIRED_FILES=(
  "$FAKE_HOME/.claude/agents/chaos-specialist.md"
  "$FAKE_HOME/.codex/agents/chaos-specialist.toml"
  "$FAKE_HOME/.config/opencode/agents/chaos-specialist.md"
  "$FAKE_HOME/.gemini/agents/chaos-specialist.md"
)
printf '%s\n' '---' 'name: "chaos-specialist"' "description: \"$RETIRED_DESCRIPTION\"" '---' >"${RETIRED_FILES[0]}"
printf '%s\n' 'name = "chaos-specialist"' "description = \"$RETIRED_DESCRIPTION\"" >"${RETIRED_FILES[1]}"
printf '%s\n' '---' "description: \"$RETIRED_DESCRIPTION\"" 'mode: subagent' '---' >"${RETIRED_FILES[2]}"
printf '%s\n' '---' 'name: chaos-specialist' "description: $RETIRED_DESCRIPTION" '---' >"${RETIRED_FILES[3]}"
RETIRED_AGY_AGENT="$FAKE_HOME/.gemini/antigravity/agents/chaos-specialist"
mkdir -p "$RETIRED_AGY_AGENT"
printf '{"name": "chaos-specialist", "description": "%s"}\n' "$RETIRED_DESCRIPTION" >"$RETIRED_AGY_AGENT/agent.json"
ln -s "$PROJECT_ROOT/agents/chaos-specialist.md" "$RETIRED_AGY_AGENT/chaos-specialist.md"
USER_AGENT="$FAKE_HOME/.claude/agents/api-guardian.md"
printf '%s\n' '---' 'name: api-guardian' 'description: My own API agent.' '---' >"$USER_AGENT"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" none >"$TEST_ROOT/retired-agents.out" 2>&1
for retired_file in "${RETIRED_FILES[@]}"; do
  test ! -e "$retired_file" || {
    echo "setup smoke test failed: retired agent kept: $retired_file" >&2
    exit 1
  }
  grep -Fq "pruned (retired agent): $retired_file" "$TEST_ROOT/retired-agents.out"
done
test ! -e "$RETIRED_AGY_AGENT"
grep -Fqx 'description: My own API agent.' "$USER_AGENT"
rm -f "$USER_AGENT"

# Setup never links an agents folder, so a linked one is the user's, perhaps
# another checkout's agents/. The link can be the folder or one above it below
# the home folder. Setup names a retired agent it finds there, unmarked or
# marked, and leaves the file.
for linked in agents parent; do
  LINKED_AGENTS_HOME="$TEST_ROOT/linked-$linked-home"
  LINKED_AGENTS="$TEST_ROOT/dotfiles-$linked/agents"
  mkdir -p "$LINKED_AGENTS_HOME" "$LINKED_AGENTS"
  if [ "$linked" = agents ]; then
    mkdir "$LINKED_AGENTS_HOME/.claude"
    ln -s "$LINKED_AGENTS" "$LINKED_AGENTS_HOME/.claude/agents"
  else
    ln -s "${LINKED_AGENTS%/agents}" "$LINKED_AGENTS_HOME/.claude"
  fi
  printf '%s\n' '---' 'name: "chaos-specialist"' "description: \"$RETIRED_DESCRIPTION\"" '---' \
    >"$LINKED_AGENTS/chaos-specialist.md"
  printf '%s\n' '---' 'description: "Old"' \
    '# agents-grimoire: generated from agents/retired-marked.md' '---' 'My edits' \
    >"$LINKED_AGENTS/retired-marked.md"
  HOME="$LINKED_AGENTS_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/linked-agents.out" 2>&1
  for kept in chaos-specialist retired-marked; do
    test -f "$LINKED_AGENTS/$kept.md" || {
      echo "setup smoke test failed: linked $linked: retired $kept pruned from a linked folder" >&2
      exit 1
    }
    grep -Fq "kept (retired agent in a linked folder): $LINKED_AGENTS_HOME/.claude/agents/$kept.md" \
      "$TEST_ROOT/linked-agents.out" || {
      echo "setup smoke test failed: linked $linked: setup did not name the kept $kept" >&2
      exit 1
    }
  done
done

# Every agent deleted from agents/ needs a RETIRED_AGENTS entry, or its
# generated copies outlive it. The personalities that moved to souls/ had no
# description and were never installed as agents, so they need none.
if git -C "$PROJECT_ROOT" rev-parse --verify -q HEAD >/dev/null; then
  while IFS= read -r deleted_agent; do
    [ ! -e "$PROJECT_ROOT/$deleted_agent" ] || continue
    deleting_commit="$(git -C "$PROJECT_ROOT" log -1 --format=%H -- "$deleted_agent")"
    deleted_description="$(git -C "$PROJECT_ROOT" show "$deleting_commit^:$deleted_agent" |
      sed -n 's/^description: //p' | head -1)"
    [ -n "$deleted_description" ] || continue
    retired_entry="$(basename "$deleted_agent" .md)|$deleted_description"
    grep -Fq "\"$retired_entry\"" "$PROJECT_ROOT/setup.sh" || {
      echo "setup smoke test failed: RETIRED_AGENTS lacks $retired_entry" >&2
      exit 1
    }
  done < <(git -C "$PROJECT_ROOT" log --no-renames --diff-filter=D --name-only --format= HEAD -- 'agents/*.md' | sort -u)
fi

# Cleanup must honor both --only and --skip, including Antigravity's alias.
# Unselected stale links must survive. Setup no longer configures Gemini CLI,
# so it leaves the links earlier runs put in ~/.gemini/skills and
# ~/.gemini/commands alone, and rejects the name.
STALE_SKILL_DIRS=(
  "$FAKE_HOME/.claude/skills"
  "$FAKE_HOME/.agents/skills"
)
GEMINI_SKILLS_DIR="$FAKE_HOME/.gemini/skills"
mkdir -p "$GEMINI_SKILLS_DIR" "$FAKE_HOME/.gemini/commands"
for skill_dir in "${STALE_SKILL_DIRS[@]}" "$GEMINI_SKILLS_DIR"; do
  ln -s "$PROJECT_ROOT/skills/retired-skill" "$skill_dir/retired-skill"
done
ln -s "$PROJECT_ROOT/commands/retired-command.toml" "$FAKE_HOME/.gemini/commands/retired-command.toml"
ln -s "$PROJECT_ROOT/agents/retired-agent.md" "$RETIRED_AGENT/retired-agent.md"
ln -s "$PROJECT_ROOT/skills/unslop" "$FAKE_HOME/.claude/skills/old-unslop-name"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/prune-only.out" 2>&1
test ! -L "$FAKE_HOME/.claude/skills/retired-skill"
test ! -L "$FAKE_HOME/.claude/skills/old-unslop-name"
test -L "$FAKE_HOME/.agents/skills/retired-skill"
test -L "$RETIRED_AGENT/retired-agent.md"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --skip=antigravity none >"$TEST_ROOT/prune-skip.out" 2>&1
test ! -L "$FAKE_HOME/.agents/skills/retired-skill"
test -L "$RETIRED_AGENT/retired-agent.md"

# Antigravity reads the shared folder, so an Antigravity-only run prunes it.
ln -s "$PROJECT_ROOT/skills/retired-skill" "$FAKE_HOME/.agents/skills/retired-skill"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/prune-agy.out" 2>&1
test ! -L "$FAKE_HOME/.agents/skills/retired-skill"
test ! -L "$RETIRED_AGENT/retired-agent.md"
test -L "$GEMINI_SKILLS_DIR/retired-skill"
test -L "$FAKE_HOME/.gemini/commands/retired-command.toml"
for gemini_option in --only=gemini --skip=gemini; do
  if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$PROJECT_ROOT/setup.sh" "$gemini_option" none >"$TEST_ROOT/gemini-name.out" 2>&1; then
    echo "setup smoke test failed: setup accepted $gemini_option" >&2
    exit 1
  fi
  grep -Fq "Error: unknown CLI 'gemini'." "$TEST_ROOT/gemini-name.out"
done
rm "$GEMINI_SKILLS_DIR/retired-skill" "$FAKE_HOME/.gemini/commands/retired-command.toml"

# Gemini CLI's 'gemini skills link' named links after the frontmatter name,
# which can differ from the directory. Prune keeps those links but still
# removes stale renames.
PRD_FRONTMATTER_NAME=$(sed -nE 's/^name:[[:space:]]*//p' \
  "$PROJECT_ROOT/skills/product-requirements-document/SKILL.md" | head -n1)
test "$PRD_FRONTMATTER_NAME" != product-requirements-document
ln -s "$PROJECT_ROOT/skills/product-requirements-document" \
  "$FAKE_HOME/.agents/skills/$PRD_FRONTMATTER_NAME"
ln -s "$PROJECT_ROOT/skills/tdd" "$FAKE_HOME/.agents/skills/old-tdd-name"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/prune-frontmatter.out" 2>&1
test -L "$FAKE_HOME/.agents/skills/$PRD_FRONTMATTER_NAME"
test ! -L "$FAKE_HOME/.agents/skills/old-tdd-name"
rm "$FAKE_HOME/.agents/skills/$PRD_FRONTMATTER_NAME"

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
grep -Fq 'Setup complete with warnings: 4 skill links skipped' "$TEST_ROOT/skill-collisions.out"
if grep -Fq 'Setup complete!' "$TEST_ROOT/skill-collisions.out"; then
  echo "setup smoke test failed: skill collisions reported unqualified success" >&2
  exit 1
fi

# A Claude soul wrapper imports the native skill policy alongside the soul.
ln -sfn "$PROJECT_ROOT/souls/trace.md" "$FAKE_HOME/.claude/CLAUDE.md"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude faolan >"$TEST_ROOT/claude-activate.out" 2>&1

test -f "$CLAUDE_WRAPPER"
test ! -L "$CLAUDE_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed Claude instructions -->' "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/souls/faolan.md" "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/claude/skill-loading.md" "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/instructions/authority.md" "$CLAUDE_WRAPPER"
# The baseline loads before the soul, so the soul reads as a layer on top.
test "$(grep -n "@$PROJECT_ROOT/instructions/baseline.md" "$CLAUDE_WRAPPER" | cut -d: -f1)" -lt \
  "$(grep -n "@$PROJECT_ROOT/souls/faolan.md" "$CLAUDE_WRAPPER" | cut -d: -f1)"

# The shared AGENTS.md belongs to no CLI, so even a Claude-only activation
# writes it, as a copy wrapper holding the baseline, soul, and authority policy.
SHARED_WRAPPER="$FAKE_HOME/.agents/AGENTS.md"
test -f "$SHARED_WRAPPER"
test ! -L "$SHARED_WRAPPER"
grep -Fqx '<!-- agents-grimoire: managed shared instructions -->' "$SHARED_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/faolan.md -->" "$SHARED_WRAPPER"
grep -Fqx '# Engineering baseline' "$SHARED_WRAPPER"
grep -Fqx '# Authority when instructions disagree' "$SHARED_WRAPPER"
test "$(grep -nFx '# Engineering baseline' "$SHARED_WRAPPER" | cut -d: -f1)" -lt \
  "$(grep -nFx "$(head -n 1 "$PROJECT_ROOT/souls/faolan.md")" "$SHARED_WRAPPER" | cut -d: -f1)"

# A 'none' run regenerates a stale shared copy and upgrades a soul link left by
# an older setup.
printf '%s\n' '# stale line' >>"$SHARED_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/shared-regenerate.out" 2>&1
if grep -Fq '# stale line' "$SHARED_WRAPPER"; then
  echo "setup smoke test failed: 'none' left a stale shared AGENTS.md" >&2
  exit 1
fi
ln -sfn "$PROJECT_ROOT/souls/faolan.md" "$SHARED_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/shared-legacy.out" 2>&1
test ! -L "$SHARED_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/faolan.md -->" "$SHARED_WRAPPER"

# Leaving the soul unchanged must also leave the generated wrapper intact.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/claude-none.out" 2>&1
grep -Fqx "@$PROJECT_ROOT/souls/faolan.md" "$CLAUDE_WRAPPER"

# A wrapper from an older setup gains the baseline and authority imports once,
# and keeps its other lines.
grep -Fvx -e "@$PROJECT_ROOT/instructions/authority.md" -e "@$PROJECT_ROOT/instructions/baseline.md" \
  "$CLAUDE_WRAPPER" >"$TEST_ROOT/old-wrapper"
printf '%s\n' '# added by hand' >>"$TEST_ROOT/old-wrapper"
cp "$TEST_ROOT/old-wrapper" "$CLAUDE_WRAPPER"
for run in 1 2; do
  HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/claude-upgrade-$run.out" 2>&1
done
test "$(grep -Fcx "@$PROJECT_ROOT/instructions/authority.md" "$CLAUDE_WRAPPER")" -eq 1
test "$(grep -Fcx "@$PROJECT_ROOT/instructions/baseline.md" "$CLAUDE_WRAPPER")" -eq 1
grep -Fqx '# added by hand' "$CLAUDE_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/souls/faolan.md" "$CLAUDE_WRAPPER"
# The added baseline still loads ahead of the soul.
test "$(grep -nFx "@$PROJECT_ROOT/instructions/baseline.md" "$CLAUDE_WRAPPER" | cut -d: -f1)" -lt \
  "$(grep -nFx "@$PROJECT_ROOT/souls/faolan.md" "$CLAUDE_WRAPPER" | cut -d: -f1)"

# The upgrade writes through a symlinked wrapper, such as one kept in a
# dotfiles repository, and keeps the file's mode.
DOTFILES_WRAPPER="$TEST_ROOT/dotfiles/CLAUDE.md"
mkdir -p "$(dirname "$DOTFILES_WRAPPER")"
grep -Fvx "@$PROJECT_ROOT/instructions/baseline.md" "$CLAUDE_WRAPPER" >"$DOTFILES_WRAPPER"
chmod 644 "$DOTFILES_WRAPPER"
rm "$CLAUDE_WRAPPER"
ln -s "$DOTFILES_WRAPPER" "$CLAUDE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/claude-upgrade-symlink.out" 2>&1
test "$(readlink "$CLAUDE_WRAPPER")" = "$DOTFILES_WRAPPER"
grep -Fqx "@$PROJECT_ROOT/instructions/baseline.md" "$DOTFILES_WRAPPER"
test -n "$(find "$DOTFILES_WRAPPER" -perm 644)"
rm "$CLAUDE_WRAPPER"
cp "$DOTFILES_WRAPPER" "$CLAUDE_WRAPPER"

# Disconnect removes the managed wrapper and the shared copy. It does not
# treat an unrelated regular CLAUDE.md as project-owned configuration.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude disconnect >"$TEST_ROOT/claude-disconnect.out" 2>&1
test ! -e "$CLAUDE_WRAPPER"
test ! -e "$SHARED_WRAPPER"
printf '%s\n' '# Personal Claude instructions' >"$CLAUDE_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude none >"$TEST_ROOT/claude-unmanaged.out" 2>&1
grep -Fqx '# Personal Claude instructions' "$CLAUDE_WRAPPER"
grep -Fq "Add this import to enable the engineering baseline: @$PROJECT_ROOT/instructions/baseline.md" \
  "$TEST_ROOT/claude-unmanaged.out"
grep -Fq "Add this import to enable the skill policy: @$PROJECT_ROOT/claude/skill-loading.md" \
  "$TEST_ROOT/claude-unmanaged.out"
grep -Fq "Add this import to enable the authority policy: @$PROJECT_ROOT/instructions/authority.md" \
  "$TEST_ROOT/claude-unmanaged.out"
grep -Fq "Or move personal rules to $FAKE_HOME/.claude/rules/" "$TEST_ROOT/claude-unmanaged.out"
grep -Eq '^Setup complete with warnings: .*1 instruction files not replaced' "$TEST_ROOT/claude-unmanaged.out"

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
grep -Fq "Add this import to enable the skill policy: @$PROJECT_ROOT/claude/skill-loading.md" \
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

# Activating a soul never replaces instructions setup doesn't own. It keeps
# hand-written files, prints what to add, and ends with a warning.
printf '%s\n' '# Personal Claude instructions' >"$CLAUDE_WRAPPER"
printf '%s\n' '# Personal shared instructions' >"$SHARED_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude faolan >"$TEST_ROOT/claude-activate-unmanaged.out" 2>&1
test "$(cat "$CLAUDE_WRAPPER")" = '# Personal Claude instructions'
test "$(cat "$SHARED_WRAPPER")" = '# Personal shared instructions'
grep -Fq "preserving existing instructions: $CLAUDE_WRAPPER" "$TEST_ROOT/claude-activate-unmanaged.out"
grep -Fq "Add this import to enable the personality: @$PROJECT_ROOT/souls/faolan.md" \
  "$TEST_ROOT/claude-activate-unmanaged.out"
grep -Fq "Or move personal rules to $FAKE_HOME/.claude/rules/" "$TEST_ROOT/claude-activate-unmanaged.out"
grep -Fq "preserving existing instructions: $SHARED_WRAPPER" "$TEST_ROOT/claude-activate-unmanaged.out"
grep -Eq '^Setup complete with warnings: .*2 instruction files not replaced' "$TEST_ROOT/claude-activate-unmanaged.out"
if grep -Fq 'Setup complete!' "$TEST_ROOT/claude-activate-unmanaged.out"; then
  echo "setup smoke test failed: preserved instructions reported unqualified success" >&2
  exit 1
fi
# Every row was preserved, so the run must not claim it linked the soul.
grep -Fq "Warning: $PROJECT_ROOT/souls/faolan.md was not linked" "$TEST_ROOT/claude-activate-unmanaged.out"
if grep -Fq "Linked $PROJECT_ROOT/souls/faolan.md" "$TEST_ROOT/claude-activate-unmanaged.out"; then
  echo "setup smoke test failed: a fully preserved activation reported a link" >&2
  exit 1
fi
rm "$CLAUDE_WRAPPER" "$SHARED_WRAPPER"

# When no selected CLI is installed, setup fails before it writes anything.
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=pi faolan >"$TEST_ROOT/pi-missing.out" 2>&1; then
  echo "setup smoke test failed: activation succeeded without a selected CLI" >&2
  exit 1
fi
grep -Fq 'Error: none of the selected CLIs (pi) were found in PATH.' "$TEST_ROOT/pi-missing.out"
test ! -e "$FAKE_HOME/.pi/agent/AGENTS.md"
test ! -e "$SHARED_WRAPPER"

# Claude setup checks for Python before it writes any configuration.
unlink "$FAKE_BIN/python3"
ln -s /bin/false "$FAKE_BIN/python3"
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=claude faolan >"$TEST_ROOT/claude-no-python.out" 2>&1; then
  echo "setup smoke test failed: Claude setup ran without a working python3" >&2
  exit 1
fi
unlink "$FAKE_BIN/python3"
ln -s "$REAL_SETUP_PYTHON" "$FAKE_BIN/python3"
grep -Fq 'Claude setup requires python3' "$TEST_ROOT/claude-no-python.out"
test ! -e "$CLAUDE_WRAPPER"
test ! -e "$SHARED_WRAPPER"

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
# OpenCode loads the baseline and policy from opencode.json, so a personal
# AGENTS.md misses nothing and the run does not warn about it.
if grep -Fq 'instruction files not replaced' "$TEST_ROOT/opencode-unmanaged.out"; then
  echo "setup smoke test failed: a personal OpenCode AGENTS.md produced a warning" >&2
  exit 1
fi
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode faolan >"$TEST_ROOT/opencode-activate-unmanaged.out" 2>&1
test ! -L "$OPENCODE_WRAPPER"
test "$(cat "$OPENCODE_WRAPPER")" = '# Personal OpenCode instructions'
grep -Fq "Append this file to enable the personality: $PROJECT_ROOT/souls/faolan.md" \
  "$TEST_ROOT/opencode-activate-unmanaged.out"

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

# A Codex soul is copied into the wrapper ahead of the authority policy, and the
# wrapper records the soul so later runs can regenerate stale copies.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex faolan >"$TEST_ROOT/codex-activate.out" 2>&1
test -f "$CODEX_WRAPPER"
test ! -L "$CODEX_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/faolan.md -->" "$CODEX_WRAPPER"
grep -Fqx "$(head -n 1 "$PROJECT_ROOT/souls/faolan.md")" "$CODEX_WRAPPER"
grep -Fqx '# Authority when instructions disagree' "$CODEX_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/faolan.md -->" "$SHARED_WRAPPER"

printf '%s\n' '# stale line' >>"$CODEX_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex none >"$TEST_ROOT/codex-regenerate.out" 2>&1
if grep -Fq '# stale line' "$CODEX_WRAPPER"; then
  echo "setup smoke test failed: 'none' left a stale Codex wrapper" >&2
  exit 1
fi
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/faolan.md -->" "$CODEX_WRAPPER"

# A direct soul link from an older setup becomes a wrapper with the same soul.
ln -sfn "$PROJECT_ROOT/souls/trace.md" "$CODEX_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex none >"$TEST_ROOT/codex-legacy.out" 2>&1
test ! -L "$CODEX_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/trace.md -->" "$CODEX_WRAPPER"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex disconnect >"$TEST_ROOT/codex-disconnect.out" 2>&1
test ! -e "$CODEX_WRAPPER"

printf '%s\n' '# Personal Codex instructions' >"$CODEX_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex none >"$TEST_ROOT/codex-unmanaged.out" 2>&1
test "$(cat "$CODEX_WRAPPER")" = '# Personal Codex instructions'
grep -Fq "Append this file to enable the authority policy: $PROJECT_ROOT/instructions/authority.md" \
  "$TEST_ROOT/codex-unmanaged.out"
grep -Eq '^Setup complete with warnings: .*1 instruction files not replaced' "$TEST_ROOT/codex-unmanaged.out"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex trace >"$TEST_ROOT/codex-activate-unmanaged.out" 2>&1
test "$(cat "$CODEX_WRAPPER")" = '# Personal Codex instructions'
grep -Fq "preserving existing instructions: $CODEX_WRAPPER" "$TEST_ROOT/codex-activate-unmanaged.out"

: >"$CODEX_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=codex none >"$TEST_ROOT/codex-empty-file.out" 2>&1
grep -Fqx '<!-- agents-grimoire: managed Codex instructions -->' "$CODEX_WRAPPER"

# An Antigravity soul goes into its wrapper the same way, and a run that
# selects no soul refreshes the copies but keeps the recorded soul.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy faolan >"$TEST_ROOT/agy-activate.out" 2>&1
test ! -L "$AGY_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/faolan.md -->" "$AGY_WRAPPER"
grep -Fqx "$(head -n 1 "$PROJECT_ROOT/souls/faolan.md")" "$AGY_WRAPPER"
grep -Fqx '# Authority when instructions disagree' "$AGY_WRAPPER"

printf '%s\n' '# stale line' >>"$AGY_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/agy-refresh.out" 2>&1
if grep -Fq '# stale line' "$AGY_WRAPPER"; then
  echo "setup smoke test failed: Antigravity left a stale wrapper" >&2
  exit 1
fi
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/faolan.md -->" "$AGY_WRAPPER"

ln -sfn "$PROJECT_ROOT/souls/trace.md" "$AGY_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/agy-legacy.out" 2>&1
test ! -L "$AGY_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/trace.md -->" "$AGY_WRAPPER"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy disconnect >"$TEST_ROOT/agy-disconnect.out" 2>&1
test ! -e "$AGY_WRAPPER"

printf '%s\n' '# Personal Antigravity instructions' >"$AGY_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/agy-unmanaged.out" 2>&1
test "$(cat "$AGY_WRAPPER")" = '# Personal Antigravity instructions'
grep -Fq "Append this file to enable the authority policy: $PROJECT_ROOT/instructions/authority.md" \
  "$TEST_ROOT/agy-unmanaged.out"
rm "$AGY_WRAPPER"

# Earlier versions wrote the Antigravity instructions to GEMINI.md, which
# Antigravity still reads. A run that selects no soul moves the recorded soul
# to the new wrapper and removes the old file, so the policies load once.
write_legacy_gemini_wrapper() {
  {
    echo '<!-- agents-grimoire: managed Gemini instructions -->'
    echo "<!-- soul: $PROJECT_ROOT/souls/$1.md -->"
    echo '# stale copy'
  } >"$GEMINI_WRAPPER"
}
write_legacy_gemini_wrapper faolan
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/agy-migrate.out" 2>&1
test ! -e "$GEMINI_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/faolan.md -->" "$AGY_WRAPPER"
grep -Fqx '# Authority when instructions disagree' "$AGY_WRAPPER"
grep -Fq "removed '$GEMINI_WRAPPER'" "$TEST_ROOT/agy-migrate.out"
rm "$AGY_WRAPPER"

# An older soul link migrates the same way.
ln -s "$PROJECT_ROOT/souls/trace.md" "$GEMINI_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/agy-migrate-link.out" 2>&1
test ! -e "$GEMINI_WRAPPER" && test ! -L "$GEMINI_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/trace.md -->" "$AGY_WRAPPER"

# A soul activation replaces the recorded soul, and an existing wrapper wins
# over the old file's soul.
write_legacy_gemini_wrapper faolan
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/agy-migrate-existing.out" 2>&1
test ! -e "$GEMINI_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/trace.md -->" "$AGY_WRAPPER"
write_legacy_gemini_wrapper faolan
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy cipher >"$TEST_ROOT/agy-migrate-activate.out" 2>&1
test ! -e "$GEMINI_WRAPPER"
grep -Fqx "<!-- soul: $PROJECT_ROOT/souls/cipher.md -->" "$AGY_WRAPPER"

# Disconnecting removes both managed files.
write_legacy_gemini_wrapper faolan
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy disconnect >"$TEST_ROOT/agy-migrate-disconnect.out" 2>&1
test ! -e "$GEMINI_WRAPPER"
test ! -e "$AGY_WRAPPER"

# GEMINI.md without the marker is the user's.
printf '%s\n' '# Personal Gemini instructions' >"$GEMINI_WRAPPER"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=agy none >"$TEST_ROOT/agy-migrate-personal.out" 2>&1
test "$(cat "$GEMINI_WRAPPER")" = '# Personal Gemini instructions'
rm "$GEMINI_WRAPPER" "$AGY_WRAPPER"

# Antigravity truncates a rule file past 24,000 bytes, which would cut the
# authority policy off the end of its wrapper. Keep every soul's wrapper well
# under that.
for soul_file in "$PROJECT_ROOT"/souls/*.md; do
  wrapper_bytes=$(($(wc -c <"$soul_file") + $(wc -c <"$PROJECT_ROOT/instructions/baseline.md") +
    $(wc -c <"$PROJECT_ROOT/instructions/authority.md") + 1000))
  if [ "$wrapper_bytes" -gt 24000 ]; then
    echo "setup smoke test failed: the Antigravity wrapper for $soul_file would exceed 24,000 bytes" >&2
    exit 1
  fi
done

# The explicit flag must be the only path that attempts the global npm install.
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-beads none >"$TEST_ROOT/install.out" 2>&1; then
  echo "setup smoke test failed: a failed explicit Beads install reported success" >&2
  exit 1
fi
grep -Fq 'Installing or updating the optional Beads CLI (explicitly requested)' "$TEST_ROOT/install.out"
grep -Fq 'Failed to install Beads' "$TEST_ROOT/install.out"

# Existing and newly installed Beads must persist the metrics opt-out. Every
# setup-time bd invocation must also have reporting disabled in its environment.
BEADS_ARGS_LOG="$TEST_ROOT/beads-args.log"
export BEADS_ARGS_LOG
cat >"$FAKE_BIN/bd" <<'SH'
#!/usr/bin/env bash
test "${BD_DISABLE_METRICS-}" = true || exit 90
printf '%s\n' "$*" >>"$BEADS_ARGS_LOG"
case "$*" in
  version) echo 'bd version privacy-test' ;;
  'where --help' | 'prime --help' | 'ready --help' | 'show --help' | 'update --help' | 'close --help') exit 0 ;;
  'metrics off') exit "${BEADS_TEST_METRICS_EXIT:-0}" ;;
  *) exit 1 ;;
esac
SH
chmod +x "$FAKE_BIN/bd"
unlink "$FAKE_BIN/npm"
ln -s /bin/true "$FAKE_BIN/npm"
for install_mode in existing install; do
  : >"$BEADS_ARGS_LOG"
  BEADS_FLAGS=()
  [ "$install_mode" != install ] || BEADS_FLAGS+=(--install-beads)
  HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" BD_DISABLE_METRICS=false \
    "$PROJECT_ROOT/setup.sh" "${BEADS_FLAGS[@]}" --only=opencode none >"$TEST_ROOT/beads-$install_mode.out" 2>&1
  test "$(grep -Fxc 'metrics off' "$BEADS_ARGS_LOG")" -eq 1
  grep -Fq 'Beads usage metrics disabled' "$TEST_ROOT/beads-$install_mode.out"
done
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" BEADS_TEST_METRICS_EXIT=1 \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/beads-privacy-failed.out" 2>&1; then
  echo "setup smoke test failed: a failed Beads metrics opt-out reported success" >&2
  exit 1
fi
grep -Fq 'Could not disable Beads usage metrics' "$TEST_ROOT/beads-privacy-failed.out"
unset BEADS_ARGS_LOG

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

# OCR can be installed alone. Stub Git so the
# prerequisite tests do not depend on the host's installed version.
cat >"$FAKE_BIN/git" <<'SH'
#!/usr/bin/env bash
test "$*" = '--version' || exit 1
echo "git version ${OCR_TEST_GIT_VERSION:-2.43.0}"
SH
chmod +x "$FAKE_BIN/git"
cat >"$FAKE_BIN/node" <<'SH'
#!/usr/bin/env bash
test "$*" = '--version' || exit 1
echo "${OCR_TEST_NODE_VERSION:-v22.20.0}"
SH
chmod +x "$FAKE_BIN/node"
unlink "$FAKE_BIN/npm"
ln -s /bin/false "$FAKE_BIN/npm"
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-open-code-review none >"$TEST_ROOT/ocr-failed.out" 2>&1; then
  echo "setup smoke test failed: a failed OCR install reported success" >&2
  exit 1
fi
grep -Fq 'Failed to install Open Code Review' "$TEST_ROOT/ocr-failed.out"

unlink "$FAKE_BIN/npm"
ln -s /bin/true "$FAKE_BIN/npm"
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-open-code-review none >"$TEST_ROOT/ocr-missing.out" 2>&1; then
  echo "setup smoke test failed: a missing post-install ocr reported success" >&2
  exit 1
fi
grep -Fq "'ocr' is not available in PATH" "$TEST_ROOT/ocr-missing.out"

# Accept only the read-only capability checks. Any provider setup, review, or
# project initialization command makes this fixture fail.
cat >"$FAKE_BIN/ocr" <<'SH'
#!/usr/bin/env bash
case "$*" in
  version) echo "${OCR_TEST_IDENTITY:-open-code-review v1.12.9}" ;;
  'delegate preview --help') exit 0 ;;
  'delegate rule --help') exit "${OCR_TEST_RULE_EXIT:-0}" ;;
  *) exit 1 ;;
esac
SH
chmod +x "$FAKE_BIN/ocr"
for failure in identity rule; do
  OCR_TEST_IDENTITY='open-code-review v1.12.9'
  OCR_TEST_RULE_EXIT=0
  if [ "$failure" = identity ]; then
    OCR_TEST_IDENTITY='unrelated optical character recognition tool'
  else
    OCR_TEST_RULE_EXIT=1
  fi
  export OCR_TEST_IDENTITY OCR_TEST_RULE_EXIT
  if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
    "$PROJECT_ROOT/setup.sh" --install-open-code-review none >"$TEST_ROOT/ocr-incompatible.out" 2>&1; then
    echo "setup smoke test failed: incompatible OCR ($failure) reported success" >&2
    exit 1
  fi
  grep -Fq "'ocr' is incompatible or unhealthy in PATH" "$TEST_ROOT/ocr-incompatible.out"
done

# An incompatible optional installation must not prevent ordinary setup.
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/ocr-warning.out" 2>&1
grep -Fq 'Warning: Open Code Review delegation is unavailable' "$TEST_ROOT/ocr-warning.out"
grep -Fq 'Setup complete' "$TEST_ROOT/ocr-warning.out"
test ! -e "$FAKE_HOME/.opencodereview"
unset OCR_TEST_IDENTITY OCR_TEST_RULE_EXIT

OCR_INSTALL_LOG="$TEST_ROOT/ocr-install.log"
export OCR_INSTALL_LOG
unlink "$FAKE_BIN/npm"
cat >"$FAKE_BIN/npm" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$OCR_INSTALL_LOG"
test "$*" = 'install -g @alibaba-group/open-code-review@1.12.9'
SH
chmod +x "$FAKE_BIN/npm"
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" OCR_TEST_GIT_VERSION=2.40.9 \
  "$PROJECT_ROOT/setup.sh" --install-open-code-review none >"$TEST_ROOT/ocr-old-git.out" 2>&1; then
  echo "setup smoke test failed: OCR accepted unsupported Git" >&2
  exit 1
fi
grep -Fq 'requires Git >= 2.41' "$TEST_ROOT/ocr-old-git.out"
test ! -e "$OCR_INSTALL_LOG"
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" OCR_TEST_NODE_VERSION=v12.22.0 \
  "$PROJECT_ROOT/setup.sh" --install-open-code-review none >"$TEST_ROOT/ocr-old-node.out" 2>&1; then
  echo "setup smoke test failed: OCR accepted unsupported Node.js" >&2
  exit 1
fi
grep -Fq 'requires Node.js >= 14' "$TEST_ROOT/ocr-old-node.out"
test ! -e "$OCR_INSTALL_LOG"

HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" OCR_TEST_GIT_VERSION=2.41.0 \
  "$PROJECT_ROOT/setup.sh" --install-open-code-review --only=opencode none >"$TEST_ROOT/ocr-install.out" 2>&1
grep -Fxq 'install -g @alibaba-group/open-code-review@1.12.9' "$OCR_INSTALL_LOG"
test "$(wc -l <"$OCR_INSTALL_LOG")" -eq 1
grep -Fq 'Detected compatible Open Code Review CLI for delegation' "$TEST_ROOT/ocr-install.out"
# A compatible OCR gets the global rules. OCR resolves rule file paths relative
# to ~/.opencodereview, so check them through the installed links.
test "$(readlink "$FAKE_HOME/.opencodereview/rule.json")" = "$PROJECT_ROOT/open-code-review/rule.json"
test "$(readlink "$FAKE_HOME/.opencodereview/rules")" = "$PROJECT_ROOT/open-code-review/rules"
python3 - "$FAKE_HOME/.opencodereview" <<'PY'
import json
import sys
from pathlib import Path

home = Path(sys.argv[1])
rules = json.loads((home / "rule.json").read_text())["rules"]
assert {rule["path"] for rule in rules} == {"**/*.vue", "**/*.{ts,js,tsx,jsx,mjs,cjs}"}
for rule in rules:
    assert rule["merge_system_rule"] is False, rule["path"]
    assert (home / rule["rule"]).is_file(), rule["rule"]
PY
unlink "$FAKE_BIN/npm"
ln -s /bin/false "$FAKE_BIN/npm"
# A user's own global rule file is preserved, and neither rule path is linked.
unlink "$FAKE_HOME/.opencodereview/rule.json"
printf '%s\n' '{"rules": []}' >"$FAKE_HOME/.opencodereview/rule.json"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/ocr-preserve.out" 2>&1
grep -Fq 'Setup complete' "$TEST_ROOT/ocr-preserve.out"
grep -Fq "preserving existing path: $FAKE_HOME/.opencodereview/rule.json" "$TEST_ROOT/ocr-preserve.out"
test ! -L "$FAKE_HOME/.opencodereview/rule.json"
grep -Fqx '{"rules": []}' "$FAKE_HOME/.opencodereview/rule.json"

# Once that file is moved aside, detection alone relinks the rules.
rm "$FAKE_HOME/.opencodereview/rule.json"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --only=opencode none >"$TEST_ROOT/ocr-detect.out" 2>&1
grep -Fq 'Setup complete' "$TEST_ROOT/ocr-detect.out"
test "$(readlink "$FAKE_HOME/.opencodereview/rule.json")" = "$PROJECT_ROOT/open-code-review/rule.json"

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

# The full toolset must report an OCR installation failure too.
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-review-tools --only=opencode none >"$TEST_ROOT/review-ocr-failed.out" 2>&1; then
  echo "setup smoke test failed: the toolset ignored an OCR install failure" >&2
  exit 1
fi
grep -Fq 'Failed to install Open Code Review' "$TEST_ROOT/review-ocr-failed.out"

unlink "$FAKE_BIN/npm"
cat >"$FAKE_BIN/npm" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$OCR_INSTALL_LOG"
test "$*" = 'install -g @alibaba-group/open-code-review@1.12.9'
SH
chmod +x "$FAKE_BIN/npm"
: >"$OCR_INSTALL_LOG"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-review-tools --only=opencode none >"$TEST_ROOT/review-install.out" 2>&1

grep -Fxq 'install -g @alibaba-group/open-code-review@1.12.9' "$OCR_INSTALL_LOG"
test "$(wc -l <"$OCR_INSTALL_LOG")" -eq 1
grep -Fq 'Detected compatible Open Code Review CLI for delegation' "$TEST_ROOT/review-install.out"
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

# Combining both flags still installs OCR exactly once.
: >"$OCR_INSTALL_LOG"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-review-tools --install-open-code-review --only=opencode none >"$TEST_ROOT/review-both.out" 2>&1
test "$(wc -l <"$OCR_INSTALL_LOG")" -eq 1
unlink "$FAKE_BIN/git"

# The security flag is independent of the review-tool flag. Stub only its
# Python entry point here; security-tools-smoke.py exercises the real helper.
SECURITY_INSTALL_LOG="$TEST_ROOT/security-install.log"
export SECURITY_INSTALL_LOG REAL_SETUP_PYTHON
unlink "$FAKE_BIN/python3"
cat >"$FAKE_BIN/python3" <<'SH'
#!/usr/bin/env bash
case "${1-}" in
  */security/install-gitleaks.py)
    printf '%s\n' "$*" >>"$SECURITY_INSTALL_LOG"
    test "${SECURITY_INSTALL_FAIL:-0}" = 0 || exit 1
    mkdir -p "$2"
    printf '%s\n' '#!/bin/sh' 'echo 8.30.1' >"$2/gitleaks"
    chmod +x "$2/gitleaks"
    ;;
  *) exec "$REAL_SETUP_PYTHON" "$@" ;;
esac
SH
chmod +x "$FAKE_BIN/python3"
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" SECURITY_INSTALL_FAIL=1 \
  "$PROJECT_ROOT/setup.sh" --install-security-tools --only=opencode none >"$TEST_ROOT/security-failed.out" 2>&1; then
  echo "setup smoke test failed: a failed security-tool install reported success" >&2
  exit 1
fi
grep -Fq 'Failed to install Gitleaks' "$TEST_ROOT/security-failed.out"
test ! -e "$FAKE_HOME/.local/bin/gitleaks"

# Setup settles the personality before any optional install starts, so an
# interactive prompt never waits behind a download.
if HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" SECURITY_INSTALL_FAIL=1 \
  "$PROJECT_ROOT/setup.sh" --install-security-tools --only=opencode </dev/null >"$TEST_ROOT/security-soul-order.out" 2>&1; then
  echo "setup smoke test failed: a failed security-tool install reported success" >&2
  exit 1
fi
test "$(grep -nF 'leaving the current personality unchanged' "$TEST_ROOT/security-soul-order.out" | cut -d: -f1)" -lt \
  "$(grep -nF 'Installing the optional Gitleaks scanner' "$TEST_ROOT/security-soul-order.out" | cut -d: -f1)"
: >"$REVIEW_INSTALL_LOG"
: >"$OCR_INSTALL_LOG"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-security-tools --only=opencode none >"$TEST_ROOT/security-install.out" 2>&1
test -x "$FAKE_HOME/.local/bin/gitleaks"
grep -Fq "$PROJECT_ROOT/security/install-gitleaks.py $FAKE_HOME/.local/bin" "$SECURITY_INSTALL_LOG"
grep -Fq "Add $FAKE_HOME/.local/bin to PATH" "$TEST_ROOT/security-install.out"
test ! -s "$REVIEW_INSTALL_LOG"
test ! -s "$OCR_INSTALL_LOG"
HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
  "$PROJECT_ROOT/setup.sh" --install-review-tools --install-security-tools --only=opencode none >"$TEST_ROOT/review-security.out" 2>&1
test "$(wc -l <"$OCR_INSTALL_LOG")" -eq 1
grep -Fq 'Installing the optional Gitleaks scanner' "$TEST_ROOT/review-security.out"
unlink "$FAKE_BIN/python3"

PARANOID_REVIEWER="$PROJECT_ROOT/agents/paranoid-reviewer.md"
grep -Fq 'A failure or unavailable tool in one phase does not prevent later phases' "$PARANOID_REVIEWER"
grep -Fq 'measured cyclomatic complexity above 10' "$PARANOID_REVIEWER"
grep -Fq 'A blocking finding needs at least step 3.' "$PARANOID_REVIEWER"
grep -Fq 'Report anything below step 4 as unproven' "$PARANOID_REVIEWER"
grep -Fq "a CLI's built-in \`/code-review\` command is not it." "$PROJECT_ROOT/instructions/authority.md"
if grep -Fq 'code-review' "$PROJECT_ROOT/claude/skill-loading.md"; then
  echo "setup smoke test failed: the tdd note is still Claude-only" >&2
  exit 1
fi
if grep -Fqi 'osv' "$PARANOID_REVIEWER"; then
  echo "setup smoke test failed: paranoid-reviewer still depends on OSV" >&2
  exit 1
fi

FORGE_MASTER="$PROJECT_ROOT/agents/forge-master.md"
grep -Fq 'A task closes only after `paranoid-reviewer` approves it.' "$FORGE_MASTER"
grep -Fq 'seams named here are confirmed seams under `tdd`' "$FORGE_MASTER"

# Without Beads, forge-master dispatches from the architect's plan.md.
grep -Fq '## Without Beads' "$FORGE_MASTER"
grep -Fq 'every step in its `Depends on` line is checked' "$FORGE_MASTER"
grep -Fq 'goes back to `technical-architect`' "$FORGE_MASTER"
grep -Fqx 'disallowedTools: Write, WebSearch, WebFetch' "$FAKE_HOME/.claude/agents/forge-master.md"
grep -Fq 'invokes `technical-architect` has asked for `ARCHITECTURE.md`' "$PROJECT_ROOT/instructions/authority.md"

# Tasks without a stack specialist go to journeyman.
grep -Fq 'Send everything else to `journeyman`' "$FORGE_MASTER"
for retired in api-guardian chaos-specialist platform-nomad; do
  test ! -e "$PROJECT_ROOT/agents/$retired.md"
  if grep -Fq "$retired" "$FORGE_MASTER"; then
    echo "setup smoke test failed: forge-master still dispatches $retired" >&2
    exit 1
  fi
done
# Every executor shares the subagent rule and handoff, and keeps no memory.
for executor in journeyman pragmatic-gopher vue-artisan; do
  executor_file="$PROJECT_ROOT/agents/$executor.md"
  grep -Fq 'Without them, take the option that changes the least if it is cheap to reverse' "$executor_file"
  grep -Fq 'a claim you didn'"'"'t run is a claim it will mark unproven.' "$executor_file"
  grep -Fq 'Do not close a task that an orchestrator dispatched.' "$executor_file"
  grep -Fqx 'disallowedTools: Agent' "$FAKE_HOME/.claude/agents/$executor.md"
  if grep -Fq 'save_memory' "$executor_file"; then
    echo "setup smoke test failed: $executor can write persistent memory" >&2
    exit 1
  fi
done
if grep -Fq 'Close the task only after successful verification' "$FORGE_MASTER"; then
  echo "setup smoke test failed: forge-master lets executors close their own tasks" >&2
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
