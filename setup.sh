#!/usr/bin/env bash
# Setup script for agent-grimoire
# This script links the skills in the skills/ directory to supported Agent CLIs.

set -euo pipefail

# Determine project root (current directory of this script)
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
SKILLS_DIR="$PROJECT_ROOT/skills"
SOULS_DIR="$PROJECT_ROOT/souls"

# --- 1. Check for Prerequisites (Beads/bd) ---
if ! command -v bd &>/dev/null; then
  echo "The 'bd' (Beads) CLI is not installed. It is required for the 'strand-weaver' skill."
  echo "Would you like to install it globally via npm? (Requires sudo if not using nvm)"
  read -rp "Install beads? (y/n): " install_beads
  if [[ "$install_beads" =~ ^[Yy]$ ]]; then
    if npm install -g @beads/bd; then
      echo "  Successfully installed Beads."
      echo "  Note: Use 'bd init --contributor' in your project root to begin."
    else
      echo "  Error: Failed to install Beads. Please install it manually: https://github.com/gastownhall/beads"
    fi
  else
    echo "  Skipping Beads installation. The 'strand-weaver' skill may not function correctly."
  fi
fi

# --- 2. Select Primary Personality ---
AVAILABLE_SOULS=($(ls "$SOULS_DIR"/*.md 2>/dev/null | xargs -n1 basename | sed 's/\.md$//'))

if [ ${#AVAILABLE_SOULS[@]} -eq 0 ]; then
  echo "No agent personalities found in $SOULS_DIR."
elif [ ${#AVAILABLE_SOULS[@]} -eq 1 ]; then
  SELECTED_SOUL="${AVAILABLE_SOULS[0]}"
  echo "Defaulting to only available personality: $SELECTED_SOUL"
else
  # Check if argument was passed
  if [ $# -gt 0 ] && [[ " ${AVAILABLE_SOULS[*]} " =~ " $1 " ]]; then
    SELECTED_SOUL="$1"
    echo "Using provided personality: $SELECTED_SOUL"
  else
    echo "Please select a primary personality:"
    for i in "${!AVAILABLE_SOULS[@]}"; do
      echo "  $((i + 1))) ${AVAILABLE_SOULS[i]}"
    done
    read -rp "Enter choice (1-${#AVAILABLE_SOULS[@]}): " choice
    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#AVAILABLE_SOULS[@]}" ]; then
      SELECTED_SOUL="${AVAILABLE_SOULS[$((choice - 1))]}"
    else
      echo "Invalid choice. Defaulting to ${AVAILABLE_SOULS[0]}."
      SELECTED_SOUL="${AVAILABLE_SOULS[0]}"
    fi
  fi
fi

if [ -n "${SELECTED_SOUL:-}" ]; then
  SOUL_SRC="$SOULS_DIR/$SELECTED_SOUL.md"
  echo "Activating primary personality globally: $SELECTED_SOUL"

  # Ensure global config directories exist
  mkdir -p "$HOME/.gemini"
  mkdir -p "$HOME/.claude"
  mkdir -p "$HOME/.agents"
  mkdir -p "$HOME/.codex"

  # Link for Codex CLI (Global)
  if [ -L "$HOME/.codex/AGENTS.md" ] || [ -f "$HOME/.codex/AGENTS.md" ]; then
    echo "  Updating existing Codex personality link..."
  fi
  ln -sfv "$SOUL_SRC" "$HOME/.codex/AGENTS.md"

  # Link for Gemini CLI (Global)
  if [ -L "$HOME/.gemini/GEMINI.md" ] || [ -f "$HOME/.gemini/GEMINI.md" ]; then
    echo "  Updating existing Gemini personality link..."
  fi
  ln -sfv "$SOUL_SRC" "$HOME/.gemini/GEMINI.md"

  # Link for Claude Code (Global)
  if [ -L "$HOME/.claude/CLAUDE.md" ] || [ -f "$HOME/.claude/CLAUDE.md" ]; then
    echo "  Updating existing Claude personality link..."
  fi
  ln -sfv "$SOUL_SRC" "$HOME/.claude/CLAUDE.md"

  # Link for Antigravity CLI (Global - AGENTS.md in ~/.agents)
  if [ -L "$HOME/.agents/AGENTS.md" ] || [ -f "$HOME/.agents/AGENTS.md" ]; then
    echo "  Updating existing ~/.agents/AGENTS.md personality link..."
  fi
  ln -sfv "$SOUL_SRC" "$HOME/.agents/AGENTS.md"

  echo "  Successfully linked $SOUL_SRC as the global primary personality."
fi

# --- 2. Link Skills ---
# TODO: Support the standard/generic .agents/skills discovery folder
# for better cross-agent compatibility without explicit linking.
LINKED_ANY=false

# 2.1 Gemini CLI (Skills & Agents)
if command -v gemini &>/dev/null; then
  echo "Configuring Gemini CLI..."

  # Link Skills
  echo "Linking skills from: $SKILLS_DIR"
  if gemini skills link "$SKILLS_DIR"; then
    echo "  Successfully linked skills to Gemini."
    LINKED_ANY=true
  else
    echo "  Warning: Failed to link skills to Gemini."
  fi

  # Link Commands
  COMMANDS_DIR="$PROJECT_ROOT/commands"
  GEMINI_COMMANDS_HOME="$HOME/.gemini/commands"
  if [ -d "$COMMANDS_DIR" ]; then
    echo "Linking commands to: $GEMINI_COMMANDS_HOME"
    mkdir -p "$GEMINI_COMMANDS_HOME"
    # Link each command file individually to allow other local commands to exist
    for cmd_file in "$COMMANDS_DIR"/*.toml; do
      if [ -f "$cmd_file" ]; then
        ln -sfv "$cmd_file" "$GEMINI_COMMANDS_HOME/$(basename "$cmd_file")"
        LINKED_ANY=true
      fi
    done
    echo "  Successfully linked commands to Gemini."
  fi

  # Copy Agents (Gemini CLI does not currently support symlinks for custom agents)
  # See: https://github.com/google-gemini/gemini-cli/issues/20079
  AGENTS_DIR="$PROJECT_ROOT/agents"
  GEMINI_AGENTS_HOME="$HOME/.gemini/agents"
  if [ -d "$AGENTS_DIR" ]; then
    echo "Installing agents to: $GEMINI_AGENTS_HOME"
    mkdir -p "$GEMINI_AGENTS_HOME"
    for agent_file in "$AGENTS_DIR"/*.md; do
      if [ -f "$agent_file" ]; then
        dest_file="$GEMINI_AGENTS_HOME/$(basename "$agent_file")"
        rm -f "$dest_file"
        cp -v "$agent_file" "$dest_file"
        LINKED_ANY=true
      fi
    done
    echo "  Successfully installed agents to Gemini."
  fi
fi

# 2.2 Claude Code (Anthropic)
if command -v claude &>/dev/null; then
  echo "Configuring Claude Code..."

  # 2.2.1 Link Skills to ~/.claude/skills
  if [ -d "$SKILLS_DIR" ]; then
    echo "  Linking skills to ~/.claude/skills..."
    mkdir -p "$HOME/.claude/skills"
    for skill in "$SKILLS_DIR"/*; do
      if [ -d "$skill" ]; then
        ln -sfv "$skill" "$HOME/.claude/skills/$(basename "$skill")"
        LINKED_ANY=true
      fi
    done
  fi

  # 2.2.2 Install Agents for Claude (Expects ~/.claude/agents/{name}.md)
  AGENTS_DIR="$PROJECT_ROOT/agents"
  if [ -d "$AGENTS_DIR" ]; then
    echo "  Installing agents to: ~/.claude/agents..."
    mkdir -p "$HOME/.claude/agents"
    for agent_file in "$AGENTS_DIR"/*.md; do
      if [ -f "$agent_file" ]; then
        ln -sfv "$agent_file" "$HOME/.claude/agents/$(basename "$agent_file")"
        LINKED_ANY=true
      fi
    done
  fi

  # 2.2.3 Install Commands for Claude (Expects ~/.claude/commands/{name}.md)
  COMMANDS_DIR="$PROJECT_ROOT/commands"
  if [ -d "$COMMANDS_DIR" ]; then
    echo "  Installing commands to: ~/.claude/commands..."
    mkdir -p "$HOME/.claude/commands"
    for cmd_file in "$COMMANDS_DIR"/*.toml; do
      if [ -f "$cmd_file" ]; then
        cmd_basename=$(basename "$cmd_file" .toml)
        
        # Extract metadata
        cmd_desc=$(grep -E "^description:" "$cmd_file" | head -n1 | sed 's/^description:[[:space:]]*//' | sed 's/^["'\'']//;s/["'\'']$//' || echo "Custom command")
        
        # Extract prompt content
        cmd_prompt=$(awk '/^prompt[[:space:]]*=[[:space:]]*"""/,/^"""/' "$cmd_file" | sed '1s/^prompt[[:space:]]*=[[:space:]]*"""//; $s/"""$//')
        
        # Convert placeholders
        # {{args}} -> $ARGUMENTS
        # !{cmd} -> !cmd (Claude uses ! for shell injection)
        cmd_prompt=$(echo "$cmd_prompt" | sed 's/{{args}}/$ARGUMENTS/g')
        cmd_prompt=$(echo "$cmd_prompt" | sed 's/!{\([^}]*\)}/!\1/g')

        cat > "$HOME/.claude/commands/$cmd_basename.md" <<EOF
---
description: $cmd_desc
---
$cmd_prompt
EOF
        LINKED_ANY=true
      fi
    done
  fi
fi

# 2.3 Antigravity CLI (agy)
if command -v agy &>/dev/null; then
  echo "Configuring Antigravity CLI (agy)..."

  # Link Skills to all potential locations (Shared, Antigravity, and Global)
  SKILL_TARGETS=(
    "$HOME/.gemini/skills"
    "$HOME/.gemini/antigravity/skills"
    "$HOME/.gemini/antigravity-cli/skills"
  )
  AGY_AGENTS_HOME="$HOME/.gemini/antigravity/agents"

  ## make sure skills directories exist
  for target in "${SKILL_TARGETS[@]}"; do
    mkdir -p "$target"
  done

  if [ -d "$SKILLS_DIR" ]; then
    for target in "${SKILL_TARGETS[@]}"; do
      echo "  Linking skills to: $target"
      for skill in "$SKILLS_DIR"/*; do
        if [ -d "$skill" ]; then
          ln -sfv "$skill" "$target/$(basename "$skill")"
          LINKED_ANY=true
        fi
      done
    done
  fi

  # Install Agents (Antigravity expects agents/{agent_name}/agent.json)
  AGENTS_DIR="$PROJECT_ROOT/agents"
  if [ -d "$AGENTS_DIR" ]; then
    echo "  Installing agents to: $AGY_AGENTS_HOME"
    mkdir -p "$AGY_AGENTS_HOME"
    for agent_file in "$AGENTS_DIR"/*.md; do
      if [ -f "$agent_file" ]; then
        agent_basename=$(basename "$agent_file" .md)
        agent_dest_dir="$AGY_AGENTS_HOME/$agent_basename"
        mkdir -p "$agent_dest_dir"

        # Extract name and description from frontmatter
        agent_name=$(grep -E "^name:" "$agent_file" | head -n1 | sed 's/^name:[[:space:]]*//' | sed 's/^["'\'']//;s/["'\'']$//' || echo "$agent_basename")
        agent_desc=$(grep -E "^description:" "$agent_file" | head -n1 | sed 's/^description:[[:space:]]*//' | sed 's/^["'\'']//;s/["'\'']$//' || echo "AI Agent specialist")

        # Generate agent.json
        cat >"$agent_dest_dir/agent.json" <<EOF
{
  "name": "$agent_name",
  "description": "$agent_desc",
  "instructions": "$agent_basename.md"
}
EOF
        # Link the instructions file
        ln -sfv "$agent_file" "$agent_dest_dir/$agent_basename.md"
        LINKED_ANY=true
      fi
    done
  fi
fi

# 2.4 Codex CLI
if command -v codex &>/dev/null; then
  echo "Configuring Codex CLI..."

  # Link Skills to ~/.codex/skills
  if [ -d "$SKILLS_DIR" ]; then
    echo "  Linking skills to ~/.codex/skills..."
    mkdir -p "$HOME/.codex/skills"
    for skill in "$SKILLS_DIR"/*; do
      if [ -d "$skill" ]; then
        ln -sfv "$skill" "$HOME/.codex/skills/$(basename "$skill")"
        LINKED_ANY=true
      fi
    done
  fi

  # Install Agents for Codex (Expects ~/.codex/agents/{name}.toml)
  AGENTS_DIR="$PROJECT_ROOT/agents"
  if [ -d "$AGENTS_DIR" ]; then
    echo "  Installing agents to: ~/.codex/agents..."
    mkdir -p "$HOME/.codex/agents"
    for agent_file in "$AGENTS_DIR"/*.md; do
      if [ -f "$agent_file" ]; then
        agent_basename=$(basename "$agent_file" .md)
        # Extract name and description from frontmatter
        agent_name=$(grep -E "^name:" "$agent_file" | head -n1 | sed 's/^name:[[:space:]]*//' | sed 's/^["'\'']//;s/["'\'']$//' || echo "$agent_basename")
        agent_desc=$(grep -E "^description:" "$agent_file" | head -n1 | sed 's/^description:[[:space:]]*//' | sed 's/^["'\'']//;s/["'\'']$//' || echo "AI Agent specialist")

        # Extract instructions (everything after the second ---)
        instructions=$(awk 'BEGIN {count=0} /^---$/ {count++; next} count >= 2 {print}' "$agent_file")

        cat >"$HOME/.codex/agents/$agent_basename.toml" <<EOF
name = "$agent_name"
description = "$agent_desc"

[instructions]
text = """
$instructions
"""
EOF
        LINKED_ANY=true
      fi
    done
  fi

  # Install Commands for Codex (Expects ~/.codex/prompts/{name}.md)
  COMMANDS_DIR="$PROJECT_ROOT/commands"
  if [ -d "$COMMANDS_DIR" ]; then
    echo "  Installing commands to: ~/.codex/prompts..."
    mkdir -p "$HOME/.codex/prompts"
    for cmd_file in "$COMMANDS_DIR"/*.toml; do
      if [ -f "$cmd_file" ]; then
        cmd_basename=$(basename "$cmd_file" .toml)

        # Extract prompt content (handling multi-line strings)
        # This is a bit tricky with sed/grep for TOML, using awk for better reliability
        cmd_prompt=$(awk '/^prompt[[:space:]]*=[[:space:]]*"""/,/^"""/' "$cmd_file" | sed '1s/^prompt[[:space:]]*=[[:space:]]*"""//; $s/"""$//')

        # Convert Gemini placeholders to Codex placeholders
        # {{args}} -> $ARGUMENTS
        # !{cmd} -> instructions to run cmd (since Codex is an agent)
        cmd_prompt=$(echo "$cmd_prompt" | sed 's/{{args}}/$ARGUMENTS/g')
        cmd_prompt=$(echo "$cmd_prompt" | sed 's/!{\([^}]*\)}/Run `\1` to get context/g')

        cat >"$HOME/.codex/prompts/$cmd_basename.md" <<EOF
$cmd_prompt
EOF
        LINKED_ANY=true
      fi
    done
  fi
fi

if [ "$LINKED_ANY" = false ]; then
  echo "Error: No supported Agent CLI (gemini, claude, agy, codex) found in PATH."
  echo "Please install at least one supported CLI to link these skills."
  exit 1
fi

echo "Setup complete!"
