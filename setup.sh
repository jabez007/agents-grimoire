#!/usr/bin/env bash
# Setup script for agent-grimoire
# This script links the skills in the skills/ directory to supported Agent CLIs.

set -euo pipefail

# Determine project root (current directory of this script)
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
SKILLS_DIR="$PROJECT_ROOT/skills"
AGENTS_DIR="$PROJECT_ROOT/agents"

# --- 1. Select Primary Personality ---
AVAILABLE_AGENTS=($(ls "$AGENTS_DIR"/*.md 2>/dev/null | xargs -n1 basename | sed 's/\.md$//'))

if [ ${#AVAILABLE_AGENTS[@]} -eq 0 ]; then
  echo "No agent personalities found in $AGENTS_DIR."
elif [ ${#AVAILABLE_AGENTS[@]} -eq 1 ]; then
  SELECTED_AGENT="${AVAILABLE_AGENTS[0]}"
  echo "Defaulting to only available agent: $SELECTED_AGENT"
else
  # Check if argument was passed
  if [ $# -gt 0 ] && [[ " ${AVAILABLE_AGENTS[*]} " =~ " $1 " ]]; then
    SELECTED_AGENT="$1"
    echo "Using provided agent: $SELECTED_AGENT"
  else
    echo "Please select a primary personality:"
    for i in "${!AVAILABLE_AGENTS[@]}"; do
      echo "  $((i + 1))) ${AVAILABLE_AGENTS[i]}"
    done
    read -rp "Enter choice (1-${#AVAILABLE_AGENTS[@]}): " choice
    if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#AVAILABLE_AGENTS[@]}" ]; then
      SELECTED_AGENT="${AVAILABLE_AGENTS[$((choice - 1))]}"
    else
      echo "Invalid choice. Defaulting to ${AVAILABLE_AGENTS[0]}."
      SELECTED_AGENT="${AVAILABLE_AGENTS[0]}"
    fi
  fi
fi

if [ -n "${SELECTED_AGENT:-}" ]; then
  AGENT_SRC="$AGENTS_DIR/$SELECTED_AGENT.md"
  echo "Activating primary personality globally: $SELECTED_AGENT"

  # Ensure global config directories exist
  mkdir -p "$HOME/.gemini"
  mkdir -p "$HOME/.claude"

  # Link for Gemini CLI (Global)
  if [ -L "$HOME/.gemini/GEMINI.md" ] || [ -f "$HOME/.gemini/GEMINI.md" ]; then
    echo "  Updating existing Gemini personality link..."
  fi
  ln -sfv "$AGENT_SRC" "$HOME/.gemini/GEMINI.md"

  # Link for Claude Code (Global)
  if [ -L "$HOME/.claude/CLAUDE.md" ] || [ -f "$HOME/.claude/CLAUDE.md" ]; then
    echo "  Updating existing Claude personality link..."
  fi
  ln -sfv "$AGENT_SRC" "$HOME/.claude/CLAUDE.md"

  echo "  Successfully linked $AGENT_SRC as the global primary personality."
fi

# --- 2. Link Skills ---
# TODO: Support the standard/generic .agents/skills discovery folder
# for better cross-agent compatibility without explicit linking.
LINKED_ANY=false
echo "Linking skills from: $SKILLS_DIR"

# Gemini CLI
if command -v gemini &>/dev/null; then
  echo "Linking to Gemini CLI..."

  # Link Skills
  if gemini skills link "$SKILLS_DIR"; then
    echo "  Successfully linked skills to Gemini."
    LINKED_ANY=true
  else
    echo "  Warning: Failed to link skills to Gemini."
  fi
fi

# Claude Code (Anthropic)
if command -v claude &>/dev/null; then
  echo "Linking to Claude Code..."
  # Claude Code uses 'plugin add' for local skill directories
  if claude plugin add "$SKILLS_DIR"; then
    echo "  Successfully linked skills to Claude Code."
    LINKED_ANY=true
  else
    echo "  Warning: Failed to link skills to Claude Code."
  fi
fi

if [ "$LINKED_ANY" = false ]; then
  echo "Error: No supported Agent CLI (gemini, claude) found in PATH."
  echo "Please install at least one supported CLI to link these skills."
  exit 1
fi

echo "Setup complete!"
