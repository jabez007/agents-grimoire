#!/usr/bin/env bash
# Setup script for agent-grimoire
# This script links the skills in the skills/ directory to supported Agent CLIs.

set -euo pipefail

# Determine project root (current directory of this script)
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
SKILLS_DIR="$PROJECT_ROOT/skills"

# TODO: Support the standard/generic .agents/skills discovery folder
# for better cross-agent compatibility without explicit linking.

LINKED_ANY=false

echo "Linking skills from: $SKILLS_DIR"

# Gemini CLI
if command -v gemini &>/dev/null; then
  echo "Linking to Gemini CLI..."
  if gemini skills link "$SKILLS_DIR"; then
    echo "  Successfully linked to Gemini."
    LINKED_ANY=true
  else
    echo "  Warning: Failed to link to Gemini."
  fi
fi

# Claude Code (Anthropic)
if command -v claude &>/dev/null; then
  echo "Linking to Claude Code..."
  # Claude Code uses 'plugin add' for local skill directories
  if claude plugin add "$SKILLS_DIR"; then
    echo "  Successfully linked to Claude Code."
    LINKED_ANY=true
  else
    echo "  Warning: Failed to link to Claude Code."
  fi
fi

if [ "$LINKED_ANY" = false ]; then
  echo "Error: No supported Agent CLI (gemini, claude) found in PATH."
  echo "Please install at least one supported CLI to link these skills."
  exit 1
fi

echo "Setup complete!"
