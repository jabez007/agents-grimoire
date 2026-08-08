#!/usr/bin/env bash
# Setup script for agent-grimoire
# This script links the skills in the skills/ directory to supported Agent CLIs.
#
# Usage:
#   setup.sh                      # prompt for a personality, configure every CLI found
#   setup.sh faolan               # use the named personality
#   setup.sh none                 # leave the current personality unchanged
#   setup.sh disconnect           # remove this repository's soul links
#   setup.sh --only=claude        # configure only the listed CLIs
#   setup.sh --skip=gemini none   # configure everything except the listed CLIs
#
# CLI names: gemini, claude, antigravity (alias: agy), codex, opencode.
# --only and --skip accept comma-separated lists and cannot be combined.

set -euo pipefail

# Determine project root (current directory of this script)
PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
SKILLS_DIR="$PROJECT_ROOT/skills"
SOULS_DIR="$PROJECT_ROOT/souls"
AGENTS_DIR="$PROJECT_ROOT/agents"
COMMANDS_DIR="$PROJECT_ROOT/commands"

SOUL_TARGETS=(
  "$HOME/.codex/AGENTS.md"
  "$HOME/.gemini/GEMINI.md"
  "$HOME/.claude/CLAUDE.md"
  "$HOME/.agents/AGENTS.md"
  "$HOME/.config/opencode/AGENTS.md"
)

is_project_soul_link() {
  local link_path="$1"
  local link_target

  [ -L "$link_path" ] || return 1
  link_target="$(readlink "$link_path")"

  [[ "$link_target" == "$SOULS_DIR/"*.md ]] &&
    [[ "${link_target#"$SOULS_DIR/"}" != */* ]]
}

has_project_soul_links() {
  local target

  for target in "${SOUL_TARGETS[@]}"; do
    if is_project_soul_link "$target"; then
      return 0
    fi
  done

  return 1
}

disconnect_project_souls() {
  local target

  for target in "${SOUL_TARGETS[@]}"; do
    if is_project_soul_link "$target"; then
      rm -v "$target"
    fi
  done
}

# Remove links this repository placed that no longer correspond to a source.
#
# Setup only ever creates links, so a source that is renamed or deleted leaves
# its old link behind. Two shapes of stale link result:
#
#   dangling  - the source is gone       (e.g. skills/diagnose was removed)
#   misnamed  - the source was renamed, so the link name no longer matches the
#               directory it points at   (e.g. a 'prd' link -> product-requirements-document)
#
# A misnamed link still resolves, so it never looks broken; it silently
# registers the same source twice under two names.
#
# Only symlinks whose target lives inside this repository are considered. A
# regular file, or a link pointing anywhere else, belongs to someone else and is
# never touched.
prune_project_links() {
  local dir="$1" entry link_target entry_name pruned=0

  [ -d "$dir" ] || return 0

  for entry in "$dir"/*; do
    [ -L "$entry" ] || continue

    link_target="$(readlink "$entry")"
    case "$link_target" in
    "$PROJECT_ROOT"/*) ;;
    *) continue ;;
    esac

    entry_name="$(basename "$entry")"
    if [ ! -e "$entry" ]; then
      rm -f "$entry" && echo "    pruned (source gone): $entry"
      pruned=$((pruned + 1))
    elif [ "$entry_name" != "$(basename "$link_target")" ]; then
      rm -f "$entry" && echo "    pruned (renamed to $(basename "$link_target")): $entry"
      pruned=$((pruned + 1))
    fi
  done

  return 0
}

extract_frontmatter_value() {
  local file="$1"
  local key="$2"

  awk -v key="$key" '
    /^---$/ { section++; next }
    section == 1 && $0 ~ ("^" key ":") {
      sub("^" key ":[[:space:]]*", "", $0)
      gsub(/^["'\''"]|["'\''"]$/, "", $0)
      print
      exit
    }
  ' "$file"
}

extract_markdown_body() {
  awk 'BEGIN { section = 0 } /^---$/ { section++; next } section >= 2 { print }' "$1"
}

extract_toml_string() {
  local file="$1"
  local key="$2"

  sed -nE "s/^${key}[[:space:]]*=[[:space:]]*\"(.*)\"$/\1/p" "$file" | head -n1
}

escape_toml_basic_string() {
  sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

escape_yaml_double_quoted() {
  sed -e 's/\\/\\\\/g' -e 's/"/\\"/g'
}

normalize_agent_prompt() {
  local source_file="$1"
  local target_cli="$2"
  local body

  body="$(extract_markdown_body "$source_file")"

  case "$target_cli" in
    claude)
      cat <<EOF
$body

## Claude Code Notes

- This agent definition was adapted from a cross-CLI source manifest during setup.
- Use Claude Code native tools and workflows when equivalent generic tool names are mentioned.
EOF
      ;;
    codex)
      cat <<EOF
$body

## Codex Notes

- This agent definition was adapted from a cross-CLI source manifest during setup.
- Use Codex native tools and workflows when equivalent generic tool names are mentioned.
EOF
      ;;
    opencode)
      cat <<EOF
$body

## OpenCode Notes

- This agent definition was adapted from a cross-CLI source manifest during setup.
- Use OpenCode native tools and workflows when equivalent generic tool names are mentioned.
EOF
      ;;
    *)
      printf '%s\n' "$body"
      ;;
  esac
}

# --- 0. Parse CLI Selection Flags ---
# --only / --skip restrict which CLIs are configured. Useful when one CLI is
# slow or unavailable and you want to exercise the rest.
ONLY_CLIS=()
SKIP_CLIS=()
CLI_LIST_RESULT=()

# Populates CLI_LIST_RESULT from a comma-separated list. Assigns to a global
# rather than echoing, so an unknown name can exit the script instead of only
# the subshell a command substitution would create.
parse_cli_list() {
  local raw_names name normalized

  CLI_LIST_RESULT=()
  IFS=',' read -r -a raw_names <<<"$1"

  for name in "${raw_names[@]}"; do
    [ -n "$name" ] || continue
    case "$name" in
    agy | antigravity) normalized="antigravity" ;;
    gemini | claude | codex | opencode) normalized="$name" ;;
    *)
      echo "Error: unknown CLI '$name'." >&2
      echo "Valid names: gemini, claude, antigravity (alias: agy), codex, opencode" >&2
      exit 1
      ;;
    esac
    CLI_LIST_RESULT+=("$normalized")
  done
}

POSITIONAL_ARGS=()
while [ $# -gt 0 ]; do
  case "$1" in
  --only=*)
    parse_cli_list "${1#*=}"
    ONLY_CLIS+=("${CLI_LIST_RESULT[@]}")
    shift
    ;;
  --only)
    [ $# -ge 2 ] || {
      echo "Error: --only requires a comma-separated list of CLIs." >&2
      exit 1
    }
    parse_cli_list "$2"
    ONLY_CLIS+=("${CLI_LIST_RESULT[@]}")
    shift 2
    ;;
  --skip=*)
    parse_cli_list "${1#*=}"
    SKIP_CLIS+=("${CLI_LIST_RESULT[@]}")
    shift
    ;;
  --skip)
    [ $# -ge 2 ] || {
      echo "Error: --skip requires a comma-separated list of CLIs." >&2
      exit 1
    }
    parse_cli_list "$2"
    SKIP_CLIS+=("${CLI_LIST_RESULT[@]}")
    shift 2
    ;;
  --)
    shift
    while [ $# -gt 0 ]; do
      POSITIONAL_ARGS+=("$1")
      shift
    done
    ;;
  *)
    POSITIONAL_ARGS+=("$1")
    shift
    ;;
  esac
done

if [ "${#ONLY_CLIS[@]}" -gt 0 ] && [ "${#SKIP_CLIS[@]}" -gt 0 ]; then
  echo "Error: --only and --skip cannot be combined." >&2
  exit 1
fi

# Restore the soul argument as $1. Guarded because expanding an empty array
# under 'set -u' would otherwise leave a single empty positional behind, which
# the personality selector would reject as an unknown personality.
if [ "${#POSITIONAL_ARGS[@]}" -gt 0 ]; then
  set -- "${POSITIONAL_ARGS[@]}"
else
  set --
fi

cli_enabled() {
  local candidate="$1" name

  if [ "${#ONLY_CLIS[@]}" -gt 0 ]; then
    for name in "${ONLY_CLIS[@]}"; do
      [ "$name" = "$candidate" ] && return 0
    done
    return 1
  fi

  if [ "${#SKIP_CLIS[@]}" -gt 0 ]; then
    for name in "${SKIP_CLIS[@]}"; do
      [ "$name" = "$candidate" ] && return 1
    done
  fi

  return 0
}

if [ "${#ONLY_CLIS[@]}" -gt 0 ]; then
  echo "Configuring only: ${ONLY_CLIS[*]}"
elif [ "${#SKIP_CLIS[@]}" -gt 0 ]; then
  echo "Skipping: ${SKIP_CLIS[*]}"
fi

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
AVAILABLE_SOULS=()
for soul_file in "$SOULS_DIR"/*.md; do
  if [ -f "$soul_file" ]; then
    AVAILABLE_SOULS+=("$(basename "$soul_file" .md)")
  fi
done
SOUL_ACTION="none"
SELECTED_SOUL=""

if [ ${#AVAILABLE_SOULS[@]} -eq 0 ]; then
  echo "No agent personalities found in $SOULS_DIR."
fi

if has_project_soul_links; then
  CAN_DISCONNECT=true
else
  CAN_DISCONNECT=false
fi

if [ $# -gt 0 ]; then
  case "$1" in
    none | --no-soul)
      echo "No personality will be selected."
      ;;
    disconnect | --disconnect-soul)
      if [ "$CAN_DISCONNECT" = true ]; then
        SOUL_ACTION="disconnect"
      else
        echo "No project soul links are currently connected."
      fi
      ;;
    *)
      for soul in "${AVAILABLE_SOULS[@]}"; do
        if [ "$1" = "$soul" ]; then
          SELECTED_SOUL="$soul"
          SOUL_ACTION="activate"
          echo "Using provided personality: $SELECTED_SOUL"
          break
        fi
      done

      if [ "$SOUL_ACTION" = "none" ]; then
        echo "Unknown personality or action: $1" >&2
        exit 1
      fi
      ;;
  esac
else
  echo "Please select a primary personality:"
  for i in "${!AVAILABLE_SOULS[@]}"; do
    echo "  $((i + 1))) ${AVAILABLE_SOULS[i]}"
  done

  NO_SOUL_CHOICE=$((${#AVAILABLE_SOULS[@]} + 1))
  echo "  $NO_SOUL_CHOICE) No soul (leave existing configuration unchanged)"

  LAST_CHOICE=$NO_SOUL_CHOICE
  if [ "$CAN_DISCONNECT" = true ]; then
    DISCONNECT_CHOICE=$((NO_SOUL_CHOICE + 1))
    LAST_CHOICE=$DISCONNECT_CHOICE
    echo "  $DISCONNECT_CHOICE) Disconnect project soul links"
  fi

  read -rp "Enter choice (1-$LAST_CHOICE): " choice
  if [[ "$choice" =~ ^[0-9]+$ ]] && [ "$choice" -ge 1 ] && [ "$choice" -le "${#AVAILABLE_SOULS[@]}" ]; then
    SELECTED_SOUL="${AVAILABLE_SOULS[$((choice - 1))]}"
    SOUL_ACTION="activate"
  elif [ "$choice" = "$NO_SOUL_CHOICE" ]; then
    echo "No personality selected."
  elif [ "$CAN_DISCONNECT" = true ] && [ "$choice" = "$DISCONNECT_CHOICE" ]; then
    SOUL_ACTION="disconnect"
  else
    echo "Invalid choice. No personality selected."
  fi
fi

if [ "$SOUL_ACTION" = "activate" ]; then
  SOUL_SRC="$SOULS_DIR/$SELECTED_SOUL.md"
  echo "Activating primary personality globally: $SELECTED_SOUL"

  # Ensure global config directories exist
  mkdir -p "$HOME/.gemini"
  mkdir -p "$HOME/.claude"
  mkdir -p "$HOME/.agents"
  mkdir -p "$HOME/.codex"
  mkdir -p "$HOME/.config/opencode"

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

  # Link for OpenCode (Global)
  if [ -L "$HOME/.config/opencode/AGENTS.md" ] || [ -f "$HOME/.config/opencode/AGENTS.md" ]; then
    echo "  Updating existing OpenCode personality link..."
  fi
  ln -sfv "$SOUL_SRC" "$HOME/.config/opencode/AGENTS.md"

  echo "  Successfully linked $SOUL_SRC as the global primary personality."
elif [ "$SOUL_ACTION" = "disconnect" ]; then
  echo "Disconnecting project soul links..."
  disconnect_project_souls
  echo "  Successfully disconnected project soul links."
fi

# --- 2. Link Skills ---
# TODO: Support project-local .agents/skills discovery for better cross-agent
# compatibility without explicit per-CLI linking.
LINKED_ANY=false

# 2.1 Gemini CLI (Skills & Agents)
if cli_enabled gemini && command -v gemini &>/dev/null; then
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
if cli_enabled claude && command -v claude &>/dev/null; then
  echo "Configuring Claude Code..."

  # 2.2.1 Link Skills to ~/.claude/skills
  if [ -d "$SKILLS_DIR" ]; then
    echo "  Linking skills to ~/.claude/skills..."
    mkdir -p "$HOME/.claude/skills"
    for skill in "$SKILLS_DIR"/*; do
      if [ -d "$skill" ]; then
        ln -sfnv "$skill" "$HOME/.claude/skills/$(basename "$skill")"
        LINKED_ANY=true
      fi
    done
  fi

  # 2.2.2 Install Agents for Claude (Expects ~/.claude/agents/{name}.md)
  if [ -d "$AGENTS_DIR" ]; then
    echo "  Installing agents to: ~/.claude/agents..."
    mkdir -p "$HOME/.claude/agents"
    for agent_file in "$AGENTS_DIR"/*.md; do
      if [ -f "$agent_file" ]; then
        agent_basename=$(basename "$agent_file" .md)
        agent_name=$(extract_frontmatter_value "$agent_file" "name")
        agent_desc=$(extract_frontmatter_value "$agent_file" "description")
        agent_name=${agent_name:-$agent_basename}
        agent_desc=${agent_desc:-AI Agent specialist}
        agent_prompt=$(normalize_agent_prompt "$agent_file" "claude")
        escaped_agent_name=$(printf '%s' "$agent_name" | escape_yaml_double_quoted)
        escaped_agent_desc=$(printf '%s' "$agent_desc" | escape_yaml_double_quoted)

        cat >"$HOME/.claude/agents/$agent_basename.md" <<EOF
---
name: "$escaped_agent_name"
description: "$escaped_agent_desc"
---
$agent_prompt
EOF
        LINKED_ANY=true
      fi
    done
  fi

  # 2.2.3 Install Commands for Claude (Expects ~/.claude/commands/{name}.md)
  if [ -d "$COMMANDS_DIR" ]; then
    echo "  Installing commands to: ~/.claude/commands..."
    mkdir -p "$HOME/.claude/commands"
    for cmd_file in "$COMMANDS_DIR"/*.toml; do
      if [ -f "$cmd_file" ]; then
        cmd_basename=$(basename "$cmd_file" .toml)
        
        # Extract metadata
        cmd_desc=$(extract_toml_string "$cmd_file" "description")
        cmd_desc=${cmd_desc:-Custom command}
        escaped_cmd_desc=$(printf '%s' "$cmd_desc" | escape_yaml_double_quoted)
        
        # Extract prompt content
        cmd_prompt=$(awk '/^prompt[[:space:]]*=[[:space:]]*"""/,/^"""/' "$cmd_file" | sed '1s/^prompt[[:space:]]*=[[:space:]]*"""//; $s/"""$//')
        
        # Convert placeholders
        # {{args}} -> $ARGUMENTS
        # !{cmd} -> !cmd (Claude uses ! for shell injection)
        cmd_prompt=$(echo "$cmd_prompt" | sed 's/{{args}}/$ARGUMENTS/g')
        cmd_prompt=$(echo "$cmd_prompt" | sed 's/!{\([^}]*\)}/!\1/g')

        cat > "$HOME/.claude/commands/$cmd_basename.md" <<EOF
---
description: "$escaped_cmd_desc"
---
$cmd_prompt
EOF
        LINKED_ANY=true
      fi
    done
  fi
fi

# 2.3 Antigravity CLI (agy)
if cli_enabled antigravity && command -v agy &>/dev/null; then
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
          ln -sfnv "$skill" "$target/$(basename "$skill")"
          LINKED_ANY=true
        fi
      done
    done
  fi

  # Install Agents (Antigravity expects agents/{agent_name}/agent.json)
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
if cli_enabled codex && command -v codex &>/dev/null; then
  echo "Configuring Codex CLI..."

  # Link skills to the shared user scope that Codex discovers.
  if [ -d "$SKILLS_DIR" ]; then
    echo "  Linking skills to ~/.agents/skills..."
    mkdir -p "$HOME/.agents/skills"
    for skill in "$SKILLS_DIR"/*; do
      if [ -d "$skill" ]; then
        ln -sfnv "$skill" "$HOME/.agents/skills/$(basename "$skill")"
        LINKED_ANY=true
      fi
    done
  fi

  # Install Agents for Codex (Expects ~/.codex/agents/{name}.toml)
  if [ -d "$AGENTS_DIR" ]; then
    echo "  Installing agents to: ~/.codex/agents..."
    mkdir -p "$HOME/.codex/agents"
    for agent_file in "$AGENTS_DIR"/*.md; do
      if [ -f "$agent_file" ]; then
        agent_basename=$(basename "$agent_file" .md)
        agent_name=$(extract_frontmatter_value "$agent_file" "name")
        agent_desc=$(extract_frontmatter_value "$agent_file" "description")
        agent_prompt=$(normalize_agent_prompt "$agent_file" "codex")
        agent_name=${agent_name:-$agent_basename}
        agent_desc=${agent_desc:-AI Agent specialist}

        escaped_name=$(printf '%s' "$agent_name" | escape_toml_basic_string)
        escaped_desc=$(printf '%s' "$agent_desc" | escape_toml_basic_string)
        escaped_prompt=$(printf '%s\n' "$agent_prompt" | escape_toml_basic_string)

        cat >"$HOME/.codex/agents/$agent_basename.toml" <<EOF
name = "$escaped_name"
description = "$escaped_desc"
developer_instructions = """
$escaped_prompt
"""
EOF
        LINKED_ANY=true
      fi
    done
  fi

  if [ -d "$COMMANDS_DIR" ]; then
    echo "  Skipping direct command install for Codex CLI."
    echo "  Codex custom commands should be exposed as skills or plugins; ~/.codex/prompts is not used."
  fi
fi

# 2.5 OpenCode
if cli_enabled opencode && command -v opencode &>/dev/null; then
  echo "Configuring OpenCode..."
  OPENCODE_HOME="$HOME/.config/opencode"

  # Link Skills to OpenCode's native global discovery path.
  if [ -d "$SKILLS_DIR" ]; then
    echo "  Linking skills to: $OPENCODE_HOME/skills..."
    mkdir -p "$OPENCODE_HOME/skills"
    for skill in "$SKILLS_DIR"/*; do
      if [ -d "$skill" ]; then
        ln -sfnv "$skill" "$OPENCODE_HOME/skills/$(basename "$skill")"
        LINKED_ANY=true
      fi
    done
  fi

  # Install Agents as OpenCode subagents.
  if [ -d "$AGENTS_DIR" ]; then
    echo "  Installing agents to: $OPENCODE_HOME/agents..."
    mkdir -p "$OPENCODE_HOME/agents"
    for agent_file in "$AGENTS_DIR"/*.md; do
      if [ -f "$agent_file" ]; then
        agent_basename=$(basename "$agent_file" .md)
        agent_desc=$(extract_frontmatter_value "$agent_file" "description")
        agent_desc=${agent_desc:-AI Agent specialist}
        agent_prompt=$(normalize_agent_prompt "$agent_file" "opencode")
        escaped_agent_desc=$(printf '%s' "$agent_desc" | escape_yaml_double_quoted)

        cat >"$OPENCODE_HOME/agents/$agent_basename.md" <<EOF
---
description: "$escaped_agent_desc"
mode: subagent
---
$agent_prompt
EOF
        LINKED_ANY=true
      fi
    done
  fi

  # Convert TOML commands to OpenCode's Markdown command format.
  if [ -d "$COMMANDS_DIR" ]; then
    echo "  Installing commands to: $OPENCODE_HOME/commands..."
    mkdir -p "$OPENCODE_HOME/commands"
    for cmd_file in "$COMMANDS_DIR"/*.toml; do
      if [ -f "$cmd_file" ]; then
        cmd_basename=$(basename "$cmd_file" .toml)
        cmd_desc=$(extract_toml_string "$cmd_file" "description")
        cmd_desc=${cmd_desc:-Custom command}
        escaped_cmd_desc=$(printf '%s' "$cmd_desc" | escape_yaml_double_quoted)
        cmd_prompt=$(awk '/^prompt[[:space:]]*=[[:space:]]*"""/,/^"""/' "$cmd_file" | sed '1s/^prompt[[:space:]]*=[[:space:]]*"""//; $s/"""$//')
        cmd_prompt=$(printf '%s\n' "$cmd_prompt" | sed 's/{{args}}/$ARGUMENTS/g')
        cmd_prompt=$(printf '%s\n' "$cmd_prompt" | sed 's/!{\([^}]*\)}/!`\1`/g')

        cat >"$OPENCODE_HOME/commands/$cmd_basename.md" <<EOF
---
description: "$escaped_cmd_desc"
---
$cmd_prompt
EOF
        LINKED_ANY=true
      fi
    done
  fi
fi

# --- 3. Prune Stale Links ---
# Runs after linking, so anything still pointing into this repository without a
# matching source is genuinely stale rather than not-yet-created.
#
# Note: only symlinked artifacts are pruned. Agents and commands that are
# generated (Claude, Codex, OpenCode, Gemini) are written as plain files, which
# are indistinguishable from ones the user wrote by hand, so removing a source
# still leaves those behind for manual cleanup.
if [ "$LINKED_ANY" = true ]; then
  echo "Pruning stale links from previous runs..."

  for prune_dir in \
    "$HOME/.claude/skills" \
    "$HOME/.agents/skills" \
    "$HOME/.config/opencode/skills" \
    "$HOME/.gemini/skills" \
    "$HOME/.gemini/antigravity/skills" \
    "$HOME/.gemini/antigravity-cli/skills" \
    "$HOME/.gemini/commands"; do
    prune_project_links "$prune_dir"
  done

  # Antigravity nests each agent as agents/<name>/<name>.md, where the .md is a
  # link into this repository. If that link is dangling the whole directory is a
  # leftover, so drop it along with the agent.json generated beside it.
  AGY_PRUNE_HOME="$HOME/.gemini/antigravity/agents"
  if [ -d "$AGY_PRUNE_HOME" ]; then
    for agent_dir in "$AGY_PRUNE_HOME"/*; do
      [ -d "$agent_dir" ] || continue
      agent_link="$agent_dir/$(basename "$agent_dir").md"
      [ -L "$agent_link" ] || continue

      agent_link_target="$(readlink "$agent_link")"
      case "$agent_link_target" in
      "$AGENTS_DIR"/*) ;;
      *) continue ;;
      esac

      if [ ! -e "$agent_link" ]; then
        rm -rf "$agent_dir" && echo "    pruned (source gone): $agent_dir"
      fi
    done
  fi

  echo "  Prune complete."
fi

if [ "$LINKED_ANY" = false ]; then
  if [ "${#ONLY_CLIS[@]}" -gt 0 ]; then
    echo "Error: none of the selected CLIs (${ONLY_CLIS[*]}) were found in PATH." >&2
  elif [ "${#SKIP_CLIS[@]}" -gt 0 ]; then
    echo "Error: no supported Agent CLI found in PATH after skipping ${SKIP_CLIS[*]}." >&2
  else
    echo "Error: No supported Agent CLI (gemini, claude, agy, codex, opencode) found in PATH." >&2
    echo "Please install at least one supported CLI to link these skills." >&2
  fi
  exit 1
fi

echo "Setup complete!"
