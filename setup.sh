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
#   setup.sh --skip=opencode none # configure everything except the listed CLIs
#   setup.sh --install-beads none # explicitly install/update the optional bd CLI
#   setup.sh --install-review-tools none # install supported reviewer tools
#   setup.sh --install-security-tools none # install the optional Gitleaks scanner
#   setup.sh --install-open-code-review none # install optional OCR delegation CLI
#   setup.sh --only=pi --with-serena none # configure Pi and the optional Serena MCP server
#   setup.sh --install-code-intelligence-tools none # install and register Serena and codebase-memory
#   setup.sh --install-serena --with-serena none # install and register Serena alone
#   setup.sh --install-codebase-memory --with-codebase-memory none # codebase-memory alone
#   setup.sh --install-mempalace --with-mempalace none # install and enable MemPalace
#   setup.sh --install-tokeneconomizer --with-tokeneconomizer none # install and enable TokenEconomizer
#   setup.sh --only=codex --install-human-oversight-tools none # add optional human oversight tools
#
# CLI names: claude, antigravity (alias: agy), codex, opencode, pi, poly.
# --only and --skip accept comma-separated lists and cannot be combined.
# Codex setup always configures Approve for me with the workspace-write sandbox.
# --install-beads explicitly authorizes a global npm install of @beads/bd.
# --install-review-tools authorizes isolated tools and a global npm OCR install.
# --install-security-tools authorizes a pinned Gitleaks binary in ~/.local/bin.
# --install-open-code-review authorizes a global npm install of the pinned OCR CLI.
# --with-serena registers Serena, using pinned uvx unless combined with --install-serena.
# Serena registration disables usage reporting and the dashboard.
# --install-serena installs pinned Serena in a persistent isolated uv tool environment.
# --install-code-intelligence-tools installs and registers both MCP servers.
# --install-codebase-memory installs a pinned native release in ~/.local/bin.
# --with-codebase-memory registers an installed codebase-memory stdio command.
# --install-mempalace installs a pinned isolated uv tool.
# --with-mempalace registers it and enables supported hooks and transcript import.
# --install-tokeneconomizer builds a pinned self-contained plugin bundle.
# --with-tokeneconomizer registers it for selected Claude Code and Codex clients.
# --install-human-oversight-tools installs the oversight group in isolation.
#
# Without a terminal (CI, redirected stdin) the script never prompts and the
# personality is left unchanged. Pass the personality positionally to configure
# one unattended. The script itself must be run from a checkout rather than
# piped to Bash.

set -euo pipefail

# The adjacent skills, souls, agents, and commands directories are the install
# source, so setup cannot determine its project root when read from stdin.
SCRIPT_SOURCE="${BASH_SOURCE[0]-}"
case "$SCRIPT_SOURCE" in
"" | /dev/stdin | /dev/fd/*)
  echo "Error: setup.sh must be run from a checked-out repository, not piped to Bash." >&2
  echo "       Clone or download the repository, then run ./setup.sh." >&2
  exit 1
  ;;
esac

# Determine project root (current directory of this script)
PROJECT_ROOT="$(cd "$(dirname "$SCRIPT_SOURCE")" &>/dev/null && pwd)"
SKILLS_DIR="$PROJECT_ROOT/skills"
SOULS_DIR="$PROJECT_ROOT/souls"
AGENTS_DIR="$PROJECT_ROOT/agents"
COMMANDS_DIR="$PROJECT_ROOT/commands"
CLAUDE_SKILL_POLICY="$PROJECT_ROOT/claude/skill-loading.md"
BASELINE_POLICY="$PROJECT_ROOT/instructions/baseline.md"
AUTHORITY_POLICY="$PROJECT_ROOT/instructions/authority.md"
CLAUDE_WRAPPER_MARKER='<!-- agents-grimoire: managed Claude instructions -->'
OPENCODE_WRAPPER_MARKER='<!-- agents-grimoire: managed OpenCode instructions -->'
CODEX_WRAPPER_MARKER='<!-- agents-grimoire: managed Codex instructions -->'
ANTIGRAVITY_WRAPPER_MARKER='<!-- agents-grimoire: managed Antigravity instructions -->'
# Marks the GEMINI.md wrapper earlier versions wrote; see migrate_gemini_wrapper.
GEMINI_WRAPPER_MARKER='<!-- agents-grimoire: managed Gemini instructions -->'
PI_WRAPPER_MARKER='<!-- agents-grimoire: managed Pi instructions -->'
SHARED_WRAPPER_MARKER='<!-- agents-grimoire: managed shared instructions -->'
PI_AGENT_HOME="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
case "$PI_AGENT_HOME" in
  '~/'*) PI_AGENT_HOME="$HOME/${PI_AGENT_HOME#\~/}" ;;
esac
# Print an absolute path with . and .. resolved from its text, as Node's
# path.resolve does. A symlink before a .. does not change the result.
lexical_path() {
  local rest="$1/" part result=""

  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    rest="${rest#*/}"
    case "$part" in
    '' | .) ;;
    ..) result="${result%/*}" ;;
    *) result="$result/$part" ;;
    esac
  done
  printf '%s\n' "${result:-/}"
}

# Pi Poly Agent runs its own pinned Pi with this profile as the agent folder.
# Setup picks it the way Poly does, PI_POLY_PROFILE and then ~/.poly/agent, and
# like Poly it does not expand a tilde in the variable.
POLY_PROFILE="${PI_POLY_PROFILE:-$HOME/.poly/agent}"
# Poly resolves the profile with path.resolve. The Pi helpers expand a leading
# tilde, so pass them the absolute path Poly would use. path.resolve starts a
# relative path at process.cwd(), the physical folder, not the shell's $PWD.
case "$POLY_PROFILE" in
  /*) ;;
  *) POLY_PROFILE="$(pwd -P)/$POLY_PROFILE" ;;
esac
POLY_PROFILE="$(lexical_path "$POLY_PROFILE")"

# Succeed when a CLI is installed. Poly also counts when its profile exists,
# because Poly run from a checkout has no poly command on PATH.
client_present() {
  case "$1" in
    antigravity) command -v agy &>/dev/null ;;
    poly) command -v poly &>/dev/null || [ -d "$POLY_PROFILE" ] ;;
    *) command -v "$1" &>/dev/null ;;
  esac
}

# Succeed when $1, or a folder above it short of $2, is a link. $1 is an
# absolute path without . or .. parts, such as lexical_path prints.
path_has_link_below() {
  local path="$1" stop="$2"

  while [ "$path" != / ] && [ "$path" != "$stop" ]; do
    [ ! -L "$path" ] || return 0
    path="${path%/*}"
    path="${path:-/}"
  done
  return 1
}

# Poly refuses a profile with a link anywhere in its path. It resolves the home
# folder before building the default profile, so links at or above $HOME are
# allowed there.
poly_profile_has_link() {
  local stop=/

  [ -n "${PI_POLY_PROFILE:-}" ] || stop="$(lexical_path "$HOME")"
  path_has_link_below "$POLY_PROFILE" "$stop"
}

# Warn once per run that setup is leaving a linked Poly profile alone.
POLY_LINK_WARNED=false
warn_poly_profile_linked() {
  [ "$POLY_LINK_WARNED" = false ] || return 0
  POLY_LINK_WARNED=true
  echo "Warning: skipping the Poly profile; its path contains a link, which Poly refuses: $POLY_PROFILE" >&2
  echo "  Point PI_POLY_PROFILE at the real folder and rerun setup." >&2
}

# Succeed when this run may write Poly's files into its profile. Poly would
# refuse a linked profile, so setup leaves it alone. Setup links skills into
# ~/.agents/skills, so a profile there can become a link partway through the
# run. Callers check right before they write, never once for the whole run.
poly_profile_writable() {
  client_present poly || return 1
  if poly_profile_has_link; then
    warn_poly_profile_linked
    return 1
  fi
}

# The profile holds Poly's credentials, and Poly creates it private to the
# user. Setup does the same when it gets there first. An earlier setup could
# leave it open, so setup also closes a profile that grants group or other
# access. The folder above it holds no credentials and keeps the user's mode.
# Pi accepts links, so Pi's folder can still be a linked Poly profile. Poly will
# not use that folder, and setup does not change its mode.
make_poly_profile() {
  (umask 077 && mkdir -p "$POLY_PROFILE")
  ! poly_profile_has_link || return 0
  # Characters 5-10 of ls -l are the group and other permissions. find -perm
  # and stat take different arguments on macOS. One path, so no name parsing.
  # shellcheck disable=SC2012
  if [ "$(ls -ldL "$POLY_PROFILE" | cut -c5-10)" != ------ ]; then
    chmod go-rwx "$POLY_PROFILE"
    echo "  made the Poly profile private: $POLY_PROFILE"
  fi
}

# Create a CLI's folder. Pi's folder can be the Poly profile, and Pi's rows run
# first, so whichever creates the profile makes it private.
make_agent_home() {
  if same_folder "$1" "$POLY_PROFILE"; then
    make_poly_profile
  else
    mkdir -p "$1"
  fi
}

# Where the primary personality is installed, one row per destination: the CLI
# whose --only/--skip selection governs the row, the label shown in progress
# output, and the path. Claude, Codex, Antigravity, Pi, Poly, and the shared
# AGENTS.md receive generated wrappers at their paths, which add the baseline
# and authority policy; OpenCode receives a direct soul link and loads the policies from its
# config. Index-matched arrays rather than one delimited string, because a $HOME
# containing the delimiter would corrupt the mapping.
#
# Every consumer below -- linking, disconnecting, and the check that decides
# whether to offer a disconnect at all -- walks this one table and applies
# soul_row_enabled to the same column, so a narrowed run cannot write one set of
# paths and remove another.
#
# The last row is the cross-CLI AGENTS.md convention rather than any single
# CLI's file, so it carries the 'all' pseudo-CLI and is written whenever a soul
# is activated. Gating it on one name would be wrong either way: Codex reads its
# global instructions from $CODEX_HOME/AGENTS.md -- that is ~/.codex/AGENTS.md,
# the first row -- and never from ~/.agents/AGENTS.md, verified with 'codex
# debug prompt-input', which renders the model-visible prompt offline; a marker
# in $CODEX_HOME/AGENTS.md appears, the same marker in ~/.agents/AGENTS.md does
# not. Meanwhile section 5.0 links skills into ~/.agents/skills for every CLI
# that reads it, so the directory is not one CLI's either. Anything that
# honours the convention picks the file up, so it is not withheld on the
# strength of which CLIs were named.
SOUL_CLIS=(codex antigravity claude opencode pi poly all)
SOUL_LABELS=(Codex Antigravity Claude OpenCode Pi Poly "shared AGENTS.md")
SOUL_TARGETS=(
  "$HOME/.codex/AGENTS.md"
  "$HOME/.gemini/config/AGENTS.md"
  "$HOME/.claude/CLAUDE.md"
  "$HOME/.config/opencode/AGENTS.md"
  "$PI_AGENT_HOME/AGENTS.md"
  "$POLY_PROFILE/AGENTS.md"
  "$HOME/.agents/AGENTS.md"
)

# True when this run is responsible for a soul row. The 'all' pseudo-CLI marks a
# path that belongs to no single CLI, so --only/--skip never withholds it.
soul_row_enabled() {
  local cli="$1"

  [ "$cli" = all ] && return 0
  cli_enabled "$cli" || return 1
  # Other rows are written whether or not their CLI is installed. A Poly row
  # would create ~/.poly on every machine, so it waits until Poly is present.
  [ "$cli" != poly ] || poly_profile_writable
}

is_project_soul_link() {
  local link_path="$1"
  local link_target

  [ -L "$link_path" ] || return 1
  link_target="$(readlink "$link_path")"

  [[ "$link_target" == "$SOULS_DIR/"*.md ]] &&
    [[ "${link_target#"$SOULS_DIR/"}" != */* ]]
}

is_project_claude_wrapper() {
  local wrapper_path="$HOME/.claude/CLAUDE.md"

  [ -f "$wrapper_path" ] || return 1
  grep -Fqx "$CLAUDE_WRAPPER_MARKER" "$wrapper_path"
}

is_project_opencode_wrapper() {
  local wrapper_path="$HOME/.config/opencode/AGENTS.md"

  [ -f "$wrapper_path" ] || return 1
  grep -Fqx "$OPENCODE_WRAPPER_MARKER" "$wrapper_path"
}

# Codex, Antigravity, and Pi get copy wrappers: generated files holding copies of the
# soul and the authority policy. Takes the path and the CLI's marker line.
is_project_copy_wrapper() {
  local wrapper_path="$1"
  local marker="$2"

  [ -f "$wrapper_path" ] && [ ! -L "$wrapper_path" ] || return 1
  grep -Fqx "$marker" "$wrapper_path"
}

# Print the soul a copy wrapper was generated from, if any.
copy_wrapper_soul() {
  sed -n 's/^<!-- soul: \(.*\) -->$/\1/p' "$1" | head -n 1
}

is_project_soul_config() {
  local index="$1"

  case "${SOUL_CLIS[index]}" in
    claude)
      is_project_claude_wrapper || is_project_soul_link "${SOUL_TARGETS[index]}"
      ;;
    opencode)
      is_project_opencode_wrapper || is_project_soul_link "${SOUL_TARGETS[index]}"
      ;;
    codex)
      is_project_copy_wrapper "${SOUL_TARGETS[index]}" "$CODEX_WRAPPER_MARKER" ||
        is_project_soul_link "${SOUL_TARGETS[index]}"
      ;;
    antigravity)
      is_project_copy_wrapper "${SOUL_TARGETS[index]}" "$ANTIGRAVITY_WRAPPER_MARKER" ||
        is_project_soul_link "${SOUL_TARGETS[index]}"
      ;;
    pi | poly)
      is_project_copy_wrapper "${SOUL_TARGETS[index]}" "$PI_WRAPPER_MARKER" ||
        is_project_soul_link "${SOUL_TARGETS[index]}"
      ;;
    all)
      is_project_copy_wrapper "${SOUL_TARGETS[index]}" "$SHARED_WRAPPER_MARKER" ||
        is_project_soul_link "${SOUL_TARGETS[index]}"
      ;;
    *)
      is_project_soul_link "${SOUL_TARGETS[index]}"
      ;;
  esac
}

# Claude Code loads every file in ~/.claude/rules/ and setup never changes that
# directory, so personal rules there can sit alongside the managed CLAUDE.md.
print_claude_rules_hint() {
  echo "  Or move personal rules to $HOME/.claude/rules/, which setup never changes, then move this file aside and rerun setup."
}

write_claude_wrapper() {
  local target="$1"
  local soul_source="${2-}"
  local wrapper_tmp

  mkdir -p "$(dirname "$target")"
  wrapper_tmp="$(mktemp "$HOME/.claude/.CLAUDE.md.XXXXXX")"
  {
    printf '%s\n\n' "$CLAUDE_WRAPPER_MARKER"
    printf '@%s\n' "$BASELINE_POLICY"
    if [ -n "$soul_source" ]; then
      printf '@%s\n' "$soul_source"
    fi
    printf '@%s\n' "$CLAUDE_SKILL_POLICY"
    printf '@%s\n' "$AUTHORITY_POLICY"
  } >"$wrapper_tmp"
  mv -v "$wrapper_tmp" "$target"
}

# Wrappers from older setup versions predate the baseline or the authority
# policy. Add a missing import in place rather than rewriting, which keeps any
# added lines. The baseline goes before the first import so it loads ahead of
# the soul, and the authority policy goes last. Writing back through the
# existing path keeps a symlinked wrapper's link and the file's mode.
upgrade_claude_wrapper() {
  local target="$1"
  local wrapper_tmp

  if ! grep -Fqx "@$BASELINE_POLICY" "$target"; then
    wrapper_tmp="$(mktemp)"
    if ! BASELINE_IMPORT="@$BASELINE_POLICY" awk '
      !added && /^@/ { print ENVIRON["BASELINE_IMPORT"]; added = 1 }
      { print }
      END { if (!added) print ENVIRON["BASELINE_IMPORT"] }
    ' "$target" >"$wrapper_tmp" || ! cat "$wrapper_tmp" >"$target"; then
      rm -f "$wrapper_tmp"
      echo "Error: could not add the baseline import to $target" >&2
      exit 1
    fi
    rm -f "$wrapper_tmp"
    echo "  Added the import for $BASELINE_POLICY to $target"
  fi
  if ! grep -Fqx "@$AUTHORITY_POLICY" "$target"; then
    printf '@%s\n' "$AUTHORITY_POLICY" >>"$target"
    echo "  Added the import for $AUTHORITY_POLICY to $target"
  fi
}

write_opencode_wrapper() {
  local target="$1"
  local wrapper_tmp

  mkdir -p "$(dirname "$target")"
  wrapper_tmp="$(mktemp "$HOME/.config/opencode/.AGENTS.md.XXXXXX")"
  printf '%s\n' "$OPENCODE_WRAPPER_MARKER" >"$wrapper_tmp"
  mv -v "$wrapper_tmp" "$target"
}

# Codex has no import syntax, and Antigravity's differs from Claude's. So these
# wrappers hold copies of the baseline, the soul, and the
# authority policy, in that order, so the soul reads as a layer on the baseline.
# Comment lines record the sources, so a later run can regenerate the copies
# after either file changes. The file is replaced only when its content would
# change.
write_copy_wrapper() {
  local target="$1"
  local marker="$2"
  local soul_source="${3-}"
  local wrapper_tmp

  mkdir -p "$(dirname "$target")"
  wrapper_tmp="$(mktemp "$(dirname "$target")/.$(basename "$target").XXXXXX")"
  {
    printf '%s\n' "$marker"
    printf '%s\n' '<!-- Generated by agents-grimoire setup.sh. Rerun setup after editing the sources. -->'
    if [ -n "$soul_source" ]; then
      printf '<!-- soul: %s -->\n' "$soul_source"
    fi
    printf '<!-- source: %s -->\n' "$BASELINE_POLICY"
    printf '<!-- source: %s -->\n' "$AUTHORITY_POLICY"
    printf '\n'
    cat "$BASELINE_POLICY"
    if [ -n "$soul_source" ]; then
      printf '\n'
      cat "$soul_source"
    fi
    printf '\n'
    cat "$AUTHORITY_POLICY"
  } >"$wrapper_tmp"
  if [ -f "$target" ] && [ ! -L "$target" ] && cmp -s "$wrapper_tmp" "$target"; then
    rm -f "$wrapper_tmp"
    return 0
  fi
  mv -v "$wrapper_tmp" "$target"
}

# Keep a copy wrapper current on a run that selects no soul. Regenerate a
# managed wrapper with the soul it recorded, upgrade a direct soul link from an
# older setup, and adopt an absent or empty regular file. Preserve anything
# else. Takes the label, path, and marker.
refresh_copy_wrapper() {
  local label="$1"
  local wrapper_path="$2"
  local marker="$3"
  local existing_soul

  if is_project_copy_wrapper "$wrapper_path" "$marker" || is_project_soul_link "$wrapper_path"; then
    if [ -L "$wrapper_path" ]; then
      existing_soul="$(readlink "$wrapper_path")"
    else
      existing_soul="$(copy_wrapper_soul "$wrapper_path")"
    fi
    if [ -n "$existing_soul" ] && [ ! -f "$existing_soul" ]; then
      echo "  Warning: the recorded $label soul no longer exists: $existing_soul" >&2
      existing_soul=""
    fi
    write_copy_wrapper "$wrapper_path" "$marker" "$existing_soul"
  elif is_adoptable_instructions_path "$wrapper_path"; then
    write_copy_wrapper "$wrapper_path" "$marker"
  else
    echo "  Preserving existing $label instructions: $wrapper_path"
    echo "  Setup won't overwrite it. Append this file to enable the engineering baseline: $BASELINE_POLICY"
    echo "  Append this file to enable the authority policy: $AUTHORITY_POLICY"
    PRESERVED_INSTRUCTIONS=$((PRESERVED_INSTRUCTIONS + 1))
  fi
}

# Earlier versions wrote the Antigravity instructions to ~/.gemini/GEMINI.md,
# shared with Gemini CLI. Antigravity reads that file as well as its own, so
# leaving it would load the policies twice. Remove a managed GEMINI.md, and on
# a run that selects no soul, carry its soul over to an Antigravity wrapper
# that setup may still claim. A soul activation or disconnect handles the
# Antigravity wrapper itself.
LEGACY_GEMINI_WRAPPER="$HOME/.gemini/GEMINI.md"
has_legacy_gemini_wrapper() {
  is_project_copy_wrapper "$LEGACY_GEMINI_WRAPPER" "$GEMINI_WRAPPER_MARKER" ||
    is_project_soul_link "$LEGACY_GEMINI_WRAPPER"
}

# Runs after the soul step, so an activation has written Antigravity's wrapper
# by then. The legacy file goes once that wrapper is setup's and loads, or on
# disconnect, from the menu or the command line. While the user's own
# AGENTS.md blocks the wrapper, GEMINI.md stays, so the soul keeps loading and
# a later run can still carry it over. A soul link whose soul is gone is
# setup's and loads nothing, so setup replaces it.
migrate_gemini_wrapper() {
  local legacy_path="$LEGACY_GEMINI_WRAPPER"
  local wrapper_path="$HOME/.gemini/config/AGENTS.md"
  local legacy_soul

  if is_project_copy_wrapper "$legacy_path" "$GEMINI_WRAPPER_MARKER"; then
    legacy_soul="$(copy_wrapper_soul "$legacy_path")"
  elif is_project_soul_link "$legacy_path"; then
    legacy_soul="$(readlink "$legacy_path")"
  else
    return 0
  fi

  if [ "$SOUL_ACTION" = disconnect ] || [ "$SOUL_REQUESTED_DISCONNECT" = true ]; then
    rm -v "$legacy_path"
    return 0
  fi
  if [ "$SOUL_ACTION" = none ] && {
    is_adoptable_instructions_path "$wrapper_path" ||
      { is_project_soul_link "$wrapper_path" && [ ! -e "$wrapper_path" ]; }
  }; then
    [ -z "$legacy_soul" ] || [ -f "$legacy_soul" ] || legacy_soul=""
    rm -f "$wrapper_path"
    write_copy_wrapper "$wrapper_path" "$ANTIGRAVITY_WRAPPER_MARKER" "$legacy_soul"
  fi
  if is_project_copy_wrapper "$wrapper_path" "$ANTIGRAVITY_WRAPPER_MARKER" ||
    { is_project_soul_link "$wrapper_path" && [ -e "$wrapper_path" ]; }; then
    rm -v "$legacy_path"
  else
    echo "Warning: keeping $legacy_path; $wrapper_path is not a working copy from setup." >&2
    echo "  Move that file aside and rerun setup to move the soul to Antigravity's file." >&2
  fi
}

# Both of these filter on soul_row_enabled, like the linking does: under
# '--only=claude' a Codex wrapper is not this run's to report on or to remove.
# Unfiltered, the menu would offer a disconnect that then deleted links for CLIs
# the run was explicitly told to leave alone. The shared AGENTS.md row is always
# in scope, so disconnect removes exactly what activation would have written.
has_project_soul_links() {
  local i

  # Disconnect also removes the GEMINI.md an earlier setup wrote.
  if soul_row_enabled antigravity && has_legacy_gemini_wrapper; then
    return 0
  fi
  for i in "${!SOUL_TARGETS[@]}"; do
    soul_row_enabled "${SOUL_CLIS[i]}" || continue
    if is_project_soul_config "$i"; then
      return 0
    fi
  done

  return 1
}

disconnect_project_souls() {
  local i

  for i in "${!SOUL_TARGETS[@]}"; do
    soul_row_enabled "${SOUL_CLIS[i]}" || continue
    if is_project_soul_config "$i"; then
      rm -v "${SOUL_TARGETS[i]}"
    fi
  done
}

# Succeed when a directory holds a skill whose frontmatter name is the given
# name. Gemini CLI's 'gemini skills link' named its links this way, and such a
# link still resolves to its skill, so it is current even when the directory
# has another name.
is_skill_named() {
  local skill_dir="$1"
  local name="$2"

  [ -f "$skill_dir/SKILL.md" ] &&
    [ "$(extract_frontmatter_value "$skill_dir/SKILL.md" name)" = "$name" ]
}

# Remove links this repository placed that no longer correspond to a source.
#
# Setup only ever creates links, so a source that is renamed or deleted leaves
# its old link behind. Two shapes of stale link result:
#
#   dangling  - the source is gone       (e.g. skills/diagnose was removed)
#   misnamed  - the source was renamed, so the link name no longer matches the
#               directory it points at   (e.g. an 'old-tdd-name' link -> skills/tdd)
#
# A misnamed link still resolves, so it never looks broken; it silently
# registers the same source twice under two names. A link named after the
# skill's frontmatter name is not misnamed (see is_skill_named).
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
    elif [ "$entry_name" != "$(basename "$link_target")" ] &&
      ! is_skill_named "$link_target" "$entry_name"; then
      rm -f "$entry" && echo "    pruned (renamed to $(basename "$link_target")): $entry"
      pruned=$((pruned + 1))
    fi
  done

  return 0
}

# Agents this repository deleted from agents/ before generated agent files
# carried a marker, as name|description. A newer agent file names its source
# in the marker, and prune_retired_generated_files removes it once that source
# is gone, so deleting an agent now needs no entry here.
#
# Setup writes agents as plain files, which look the same as agents the user
# wrote by hand, so prune_project_links cannot see them. An unmarked file counts
# as ours only when it has a retired agent's name and still carries the
# description that agent shipped with. A user's own file under the same name
# is kept.
RETIRED_AGENTS=(
  "api-guardian|Expert in API design, contracts, and resilience. Specializes in REST, gRPC, and GraphQL with a focus on contract-first development."
  "chaos-specialist|Expert in system resilience and failure mode analysis for distributed systems."
  "platform-nomad|Expert in cloud-agnostic infrastructure using Docker, Kubernetes, and Terraform. Specializes in avoiding vendor lock-in and ensuring system portability."
  "portability-architect|Expert in cloud-agnostic infrastructure using Docker, Kubernetes, and Terraform. Specializes in avoiding vendor lock-in and ensuring system portability."
)

# Succeed when reaching $1 follows a link other than one at or above the home
# folder, which moves the whole home. Walk the path as the file tools do: a
# relative path starts at the physical working folder, and .. leaves the folder
# reached so far, so a link still counts when a later .. leaves it.
path_follows_link_below_home() {
  local rest="$1/" part current="" link home physical_home

  home="$(lexical_path "$HOME")"
  physical_home="$(physical_dir "$HOME")"
  case "$1" in /*) ;; *) current="$(pwd -P)" ;; esac
  current="${current%/}"
  while [ -n "$rest" ]; do
    part="${rest%%/*}"
    rest="${rest#*/}"
    case "$part" in
    '' | .) continue ;;
    ..)
      current="${current%/*}"
      continue
      ;;
    esac
    link="$current/$part"
    current="$link"
    [ -L "$link" ] || continue
    is_at_or_above "$link" "$home" || is_at_or_above "$link" "$physical_home" || return 0
    current="$(physical_dir "$link")" || return 0
    current="${current%/}"
  done
  return 1
}

# Succeed when folder $1 is $2 or a folder above it. Both are absolute.
is_at_or_above() {
  case "$2/" in "$1"/*) return 0 ;; esac
  return 1
}

# A folder reached through a link below the home folder is the user's, perhaps
# another checkout. Setup's own links all point into this checkout, and a folder
# in this checkout holds the sources. Cleanup deletes only in the folders left.
folder_is_setup_owned() {
  local physical

  ! path_follows_link_below_home "$1" || return 1
  physical="$(physical_dir "$1")"
  case "$physical/" in
  "$(physical_dir "$PROJECT_ROOT")"/*) return 1 ;;
  esac
}

# Remove retired agents that setup generated into one CLI's agent directory.
# $2 is the path after the agent name: '.md', '.toml', or '/agent.json' for
# Antigravity's per-agent directories. No retired description contains a
# quote or backslash, so every CLI's escaping leaves it unchanged and a
# fixed-string match finds it.
prune_retired_agents() {
  local dir="$1" suffix="$2" entry name description path

  [ -d "$dir" ] || return 0

  for entry in "${RETIRED_AGENTS[@]}"; do
    name="${entry%%|*}"
    description="${entry#*|}"
    path="$dir/$name$suffix"

    [ -f "$path" ] && [ ! -L "$path" ] || continue
    grep -Fq -- "$description" "$path" || continue
    if folder_is_setup_owned "$dir"; then
      rm -f "$path" && echo "    pruned (retired agent): $path"
    else
      echo "    kept (retired agent in a linked folder): $path"
    fi
  done

  return 0
}

# Succeed when a file is byte-identical to the manifest at agents/$2 now or in
# any commit. Setup once copied manifests unchanged, so a match proves the copy
# is ours; a file the user edited never matches.
is_agent_manifest_copy() {
  local copy="$1" manifest="agents/$2" revision

  if [ -f "$PROJECT_ROOT/$manifest" ] && cmp -s "$copy" "$PROJECT_ROOT/$manifest"; then
    return 0
  fi
  git -C "$PROJECT_ROOT" rev-parse --verify -q HEAD >/dev/null 2>&1 || return 1
  while IFS= read -r revision; do
    if git -C "$PROJECT_ROOT" show "$revision:$manifest" 2>/dev/null | cmp -s - "$copy"; then
      return 0
    fi
  done < <(git -C "$PROJECT_ROOT" log --format=%H -- "$manifest")
  return 1
}

# Earlier runs copied the manifests into ~/.gemini/agents for Gemini CLI.
# Antigravity reads that directory too and refuses to start an agent whose
# tools it does not know, so remove the copies setup can prove are its own.
# In a folder that is not setup's, each manifest could be matching itself.
prune_agent_copies() {
  local dir="$1" copy

  [ -d "$dir" ] && folder_is_setup_owned "$dir" || return 0
  for copy in "$dir"/*.md; do
    [ -f "$copy" ] && [ ! -L "$copy" ] || continue
    if is_agent_manifest_copy "$copy" "$(basename "$copy")"; then
      rm -f "$copy" && echo "    pruned (agent copy): $copy"
    fi
  done
}

# Print a directory's physical path, following symlinks, or nothing when it
# does not exist. Two paths name the same directory when these match. cd -P
# follows a link before a later .., as mkdir and the other file tools do.
physical_dir() {
  (cd -P "$1" 2>/dev/null && pwd -P)
}
# Print the physical path a folder has, or will have once mkdir -p creates it:
# its nearest existing ancestor's physical path, then the rest of its name with
# . and .. resolved. No part of that rest exists, so none of it is a link.
folder_identity() {
  local path="$1" rest=""

  case "$path" in /*) ;; *) path="$PWD/$path" ;; esac
  until physical_dir "${path:-/}" >/dev/null; do
    rest="/${path##*/}$rest"
    path="${path%/*}"
  done
  lexical_path "$(physical_dir "${path:-/}")$rest"
}
same_folder() {
  [ "$(folder_identity "$1")" = "$(folder_identity "$2")" ]
}

# ln treats an existing real directory as a container, creating a nested link
# instead of installing the skill. Preserve all non-symlink destinations and
# report the collision. A link this repository made, or a broken one, is
# refreshed. A working link to a skill elsewhere is the user's and stays.
link_skill() {
  local source="$1" target="$2"

  if { [ -e "$target" ] && [ ! -L "$target" ]; } ||
    { [ -L "$target" ] && [ -e "$target" ] &&
      case "$(readlink "$target")" in "$SKILLS_DIR"/*) false ;; *) true ;; esac &&
      [ "$(physical_dir "$target")" != "$(physical_dir "$source")" ]; }; then
    echo "Warning: Skill not linked; preserving existing path: $target" >&2
    echo "  Move that path aside and rerun setup to install: $source" >&2
    SKIPPED_SKILLS=$((SKIPPED_SKILLS + 1))
    return 0
  fi

  ln -sfnv "$source" "$target"
  LINKED_ANY=true
}

# Codex, Antigravity, OpenCode, and Pi all read skills from ~/.agents/skills,
# so setup links skills there once for all of them. Claude Code reads only
# ~/.claude/skills and gets its own links.
SHARED_SKILLS_DIR="$HOME/.agents/skills"

# Succeed when this run configures an installed CLI that reads the shared
# skills folder.
uses_shared_skills() {
  local cli

  for cli in codex antigravity opencode pi poly; do
    if cli_enabled "$cli" && client_present "$cli"; then
      return 0
    fi
  done
  return 1
}

# Earlier runs also linked skills into each CLI's own folder, which now only
# duplicates the shared folder. Remove this repository's skill links from one
# such folder: stale ones, and ones whose skill the shared folder now holds.
# Leave anything else, including links to skills elsewhere.
unlink_skills_from() {
  local dir="$1" entry link_target shared

  [ -d "$dir" ] || return 0
  # PI_CODING_AGENT_DIR=~/.agents makes Pi's folder the shared one, and every
  # link there is current.
  [ "$(physical_dir "$dir")" != "$(physical_dir "$SHARED_SKILLS_DIR")" ] || return 0
  for entry in "$dir"/*; do
    [ -L "$entry" ] || continue
    link_target="$(readlink "$entry")"
    case "$link_target" in
    "$SKILLS_DIR"/*) ;;
    *) continue ;;
    esac
    # A working link goes only when the shared entry is the same skill. When
    # link_skill preserved something else there, the old link still works.
    shared="$SHARED_SKILLS_DIR/$(basename "$link_target")"
    if [ ! -e "$entry" ] || [ "$(physical_dir "$shared")" = "$(physical_dir "$entry")" ]; then
      rm -f "$entry" && echo "    removed (now in ~/.agents/skills): $entry"
    fi
  done
}

# agy lists skills from ~/.agents/skills starting with 1.5.16. Earlier versions
# read only ~/.gemini/antigravity-cli/skills. An agy whose version setup cannot
# read counts as current.
AGY_SHARED_SKILLS_VERSION=1.5.16
agy_reads_shared_skills() {
  local version

  version="$(agy --version 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)"
  [ -n "$version" ] || return 0
  awk -v have="$version" -v need="$AGY_SHARED_SKILLS_VERSION" 'BEGIN {
    split(have, a, "."); split(need, b, ".")
    for (i = 1; i <= 3; i++) if (a[i] + 0 != b[i] + 0) exit !(a[i] + 0 > b[i] + 0)
  }'
}

# Link every skill directory into one destination directory.
link_skills_into() {
  local dest_dir="$1" skill

  mkdir -p "$dest_dir"
  for skill in "$SKILLS_DIR"/*; do
    if [ -d "$skill" ]; then
      link_skill "$skill" "$dest_dir/$(basename "$skill")"
    fi
  done
}

# Succeed when setup may claim an instructions path: nothing is there, or an
# empty regular file with no instructions to preserve. A symlink never
# qualifies, even to an empty file, because another tool may own its target.
is_adoptable_instructions_path() {
  local path="$1"

  [ ! -L "$path" ] || return 1
  [ ! -e "$path" ] || { [ -f "$path" ] && [ ! -s "$path" ]; }
}

# Print the prompt block of a Gemini-format TOML command without its triple
# quotes.
extract_command_prompt() {
  awk '/^prompt[[:space:]]*=[[:space:]]*"""/,/^"""/' "$1" |
    sed '1s/^prompt[[:space:]]*=[[:space:]]*"""//; $s/"""$//'
}

# Convert Gemini command placeholders for Claude Code and OpenCode:
# {{args}} -> $ARGUMENTS
# !{cmd}   -> !`cmd` (both wrap injected shell in backticks; a bare !cmd is
#                     read as literal prompt text and never runs)
convert_command_placeholders() {
  # The single-quoted $ARGUMENTS and backticks are literal output.
  # shellcheck disable=SC2016
  sed -e 's/{{args}}/$ARGUMENTS/g' -e 's/!{\([^}]*\)}/!`\1`/g'
}

# Print a command's prompt for a CLI that runs no shell before the model reads
# the prompt: each !{cmd} becomes an instruction to run cmd. Callers replace
# {{args}} in their CLI's own way.
command_prompt_for_model() {
  extract_command_prompt "$1" | sed 's/!{\([^}]*\)}/Run `\1` and read its output./g'
}

COMMAND_SKILL_MARKER_PREFIX='<!-- agents-grimoire: generated from commands/'
# Codex reads this policy from a command skill's agents/openai.yaml.
COMMAND_SKILL_POLICY=$'policy:\n  allow_implicit_invocation: false\n'

# Print the source TOML named by a generated command skill's marker, or nothing
# when the folder is not one setup generated.
command_skill_source() {
  local skill_dir="$1"

  [ -d "$skill_dir" ] && [ ! -L "$skill_dir" ] && [ -f "$skill_dir/SKILL.md" ] &&
    [ ! -L "$skill_dir/SKILL.md" ] || return 0
  # Setup writes the marker on the first line after the frontmatter, and the
  # frontmatter opens on line 1. The same text anywhere else is the user's.
  awk 'NR == 1 { if ($0 != "---") exit; next }
    !closed { if ($0 == "---") closed = 1; next }
    { if (sub(/^<!-- agents-grimoire: generated from commands\//, "") && sub(/ -->$/, "")) print; exit }' \
    "$skill_dir/SKILL.md"
}

# Generated command and agent files carry this comment, followed by the source
# path such as commands/commit.toml. Markdown files have it inside the YAML
# frontmatter and Codex's TOML agents on their first line. Each CLI's parser
# drops the comment, so the model never sees it, and setup can tell its own
# files from ones the user wrote.
GENERATED_FILE_MARKER='# agents-grimoire: generated from'

# Write stdin to a generated file. The new text goes to a temporary file that
# is renamed over the target, so setup never writes through a symlink. A
# symlink at the target is the user's, and setup leaves it and its target. A
# directory at the target stops setup, because mv would move the file into it.
write_generated_file() {
  local target="$1" tmp

  if [ -L "$target" ]; then
    cat >/dev/null
    echo "    preserved existing $target; it is a link"
    return 0
  fi
  if [ -d "$target" ]; then
    cat >/dev/null
    echo "Error: cannot write $target; it is a directory." >&2
    return 1
  fi
  tmp="$(dirname "$target")/.$(basename "$target").$$.tmp"
  rm -f "$tmp"
  (set -C && cat >"$tmp")
  mv "$tmp" "$target"
}

# Print the source path named by a generated file's marker, or nothing when
# setup did not generate the file.
generated_file_source() {
  local file="$1"

  [ -f "$file" ] && [ ! -L "$file" ] || return 0
  case "$file" in
  *.toml)
    sed -n '1s|^# agents-grimoire: generated from \([a-z]*/[^/]*\)$|\1|p' "$file"
    ;;
  *)
    # Count the marker only inside frontmatter that opens on line 1 and closes.
    awk 'NR == 1 { if ($0 != "---") exit; next }
      $0 == "---" { if (found != "") print found; exit }
      found == "" && /^# agents-grimoire: generated from [a-z]*\/[^\/]*$/ {
        found = $0; sub(/^# agents-grimoire: generated from /, "", found)
      }' "$file"
    ;;
  esac
}

# Remove the generated files in a folder whose source is gone. $2 is the
# source folder, commands or agents, and $3 the generated files' suffix. In a
# folder setup does not own, the file may come from another checkout, so it
# stays.
prune_retired_generated_files() {
  local dir="$1" kind="$2" suffix="$3" file source

  for file in "$dir"/*"$suffix"; do
    source=$(generated_file_source "$file")
    case "$source" in
    "$kind"/*) ;;
    *) continue ;;
    esac
    [ ! -f "$PROJECT_ROOT/$source" ] || continue
    if folder_is_setup_owned "$dir"; then
      rm -f "$file" && echo "    pruned (retired ${kind%s}): $file"
    else
      echo "    kept (retired ${kind%s} in a linked folder): $file"
    fi
  done
}

# Codex and Antigravity have no custom commands, so each command reaches them
# as a skill only the user can start. Each caller passes a folder that only its
# CLI reads: OpenCode and Pi read ~/.agents/skills and already have the
# command, so a skill there would list it twice. A same-named skill without the
# marker is the user's own and stays. A generated skill whose command is gone
# is removed.
install_command_skills() {
  local dest_dir="$1" cmd_file name skill_dir desc source

  if [ -d "$COMMANDS_DIR" ]; then
    echo "  Installing commands as skills to: $dest_dir"
    mkdir -p "$dest_dir"
  fi
  for cmd_file in "$COMMANDS_DIR"/*.toml; do
    [ -f "$cmd_file" ] || continue
    name=$(basename "$cmd_file" .toml)
    skill_dir="$dest_dir/$name"
    if { [ -e "$skill_dir" ] || [ -L "$skill_dir" ]; } &&
      [ -z "$(command_skill_source "$skill_dir")" ]; then
      echo "    preserved existing $skill_dir"
      continue
    fi
    # A linked agents folder or policy file is the user's, so setup writes
    # nothing through it.
    if [ -L "$skill_dir/agents" ] || [ -L "$skill_dir/agents/openai.yaml" ]; then
      echo "    preserved existing $skill_dir; it holds a link"
      continue
    fi
    desc=$(extract_toml_string "$cmd_file" description)
    desc=$(printf '%s' "${desc:-Custom command}" | escape_yaml_double_quoted)
    mkdir -p "$skill_dir/agents"
    {
      printf '%s\n' '---' "name: $name" "description: \"$desc\"" \
        'disable-model-invocation: true' '---' \
        "$COMMAND_SKILL_MARKER_PREFIX$name.toml -->"
      command_prompt_for_model "$cmd_file" |
        sed -e 's/^{{args}}$/Follow any instructions the user gave with this request./' \
          -e "s/{{args}}/the user's instructions/g"
    } | write_generated_file "$skill_dir/SKILL.md"
    # Codex reads this policy; Antigravity reads disable-model-invocation.
    printf '%s' "$COMMAND_SKILL_POLICY" | write_generated_file "$skill_dir/agents/openai.yaml"
    LINKED_ANY=true
  done

  # Remove only the files setup wrote. Anything the user added keeps the
  # folder, so the skill stops loading but nothing of theirs is deleted. A
  # linked agents folder is the user's too, so the prune leaves its target.
  for skill_dir in "$dest_dir"/*; do
    source=$(command_skill_source "$skill_dir")
    [ -n "$source" ] && [ ! -f "$COMMANDS_DIR/$source" ] || continue
    rm -f "$skill_dir/SKILL.md"
    if [ ! -L "$skill_dir/agents" ] && [ ! -L "$skill_dir/agents/openai.yaml" ] &&
      [ "$(cat "$skill_dir/agents/openai.yaml" 2>/dev/null)" = "${COMMAND_SKILL_POLICY%$'\n'}" ]; then
      rm -f "$skill_dir/agents/openai.yaml"
    fi
    rmdir "$skill_dir/agents" 2>/dev/null || true
    if rmdir "$skill_dir" 2>/dev/null; then
      echo "    pruned (retired command): $skill_dir"
    else
      echo "    pruned (retired command): $skill_dir/SKILL.md; kept the folder for its other files"
    fi
  done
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

# Print the items of a frontmatter block list ('key:' followed by '  - item'
# lines), one per line. Agent manifests write their capabilities this way.
extract_frontmatter_list() {
  local file="$1"
  local key="$2"

  awk -v key="$key" '
    /^---$/ { section++; next }
    section != 1 { next }
    $0 ~ ("^" key ":[[:space:]]*$") { in_list = 1; next }
    in_list && /^[[:space:]]*-[[:space:]]+/ {
      sub(/^[[:space:]]*-[[:space:]]+/, "", $0)
      sub(/[[:space:]]+$/, "", $0)
      print
      next
    }
    in_list { exit }
  ' "$file"
}

# Agent manifests list what an agent may do as capabilities, which belong to
# no CLI: shell, edit (change existing files), write (create files), web,
# skills, delegate (start subagents) and ask (ask the user). Reading files is
# always allowed. Each row below names a native tool, then the capabilities
# that grant it. A generated agent is denied a native tool when its manifest
# has a capability list and grants none of that row's capabilities. Tools
# without a row, including MCP tools, stay inherited.
CLAUDE_TOOL_MAP='
Edit edit
NotebookEdit edit
Write write
Bash shell
WebSearch web
WebFetch web
Skill skills
Agent delegate
AskUserQuestion ask
'

# OpenCode's edit permission also covers its write and patch tools.
OPENCODE_PERMISSION_MAP='
edit edit write
bash shell
websearch web
webfetch web
skill skills
task delegate
question ask
'

# Antigravity's agent tools list is an allow-list, so its map grants rather
# than denies. Every agent gets the read tools. Each row names a capability,
# then the Antigravity tools it grants. Antigravity refuses to start an agent
# that names a tool it does not know, or two names for one tool: view_file and
# read_file are the same tool, for example. agy 1.2.14 starts an agent with
# every name below. The skills capability needs no row, since Antigravity
# agents read skill files.
ANTIGRAVITY_READ_TOOLS='read_file list_dir grep_search find_by_name'
ANTIGRAVITY_TOOL_MAP='
shell run_command command_status
edit edit_file
write write_file
web search_web read_url_content
delegate invoke_subagent manage_subagents
ask ask_question
'

# Print the Antigravity tools to allow an agent, one per line. Prints nothing
# for a manifest without a capability list, which keeps Antigravity's default.
allowed_antigravity_tools() {
  local agent_file="$1"
  local granted capability tools

  granted="$(extract_frontmatter_list "$agent_file" capabilities)"
  [ -n "$granted" ] || return 0

  printf '%s\n' $ANTIGRAVITY_READ_TOOLS
  while read -r capability tools; do
    [ -n "$capability" ] || continue
    if grep -Fqx -- "$capability" <<<"$granted"; then
      printf '%s\n' $tools
    fi
  done <<<"$ANTIGRAVITY_TOOL_MAP"
}

# Print the native tools to deny an agent, one per line, using one of the maps
# above. Prints nothing for a manifest without a capability list.
denied_native_tools() {
  local agent_file="$1"
  local tool_map="$2"
  local granted native sources source

  granted="$(extract_frontmatter_list "$agent_file" capabilities)"
  [ -n "$granted" ] || return 0

  while read -r native sources; do
    [ -n "$native" ] || continue
    for source in $sources; do
      if grep -Fqx -- "$source" <<<"$granted"; then
        continue 2
      fi
    done
    printf '%s\n' "$native"
  done <<<"$tool_map"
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

# Escape a single-line value for use inside a JSON string literal.
#
# Frontmatter descriptions routinely contain double quotes (see prose-critic),
# which produced syntactically invalid agent.json until this existed. Values
# come from extract_frontmatter_value, which emits exactly one line, so only
# backslash, quote and tab need handling -- there is no newline to encode.
#
# The tab rule embeds a literal tab via $'...' rather than writing '\t' in the
# expression: BSD/macOS sed does not read '\t' in a BRE as a tab, it matches the
# letter 't'. Spelled the portable way that failure is impossible; spelled the
# GNU way it silently rewrote every 't' in a name or description as '\t', which
# is still valid JSON and so never surfaced as an error.
escape_json_string() {
  sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e $'s/\t/\\\\t/g'
}

# Print the agent.json that earlier versions of setup wrote for a manifest
# into ~/.gemini/antigravity/agents/<name>/. Pruning compares against it to
# prove a leftover agent.json is ours.
legacy_antigravity_agent_json() {
  local agent_file="$1" agent_basename agent_name agent_desc

  agent_basename=$(basename "$agent_file" .md)
  agent_name=$(extract_frontmatter_value "$agent_file" "name")
  agent_desc=$(extract_frontmatter_value "$agent_file" "description")
  printf '{\n  "name": "%s",\n  "description": "%s",\n  "instructions": "%s"\n}\n' \
    "$(printf '%s' "${agent_name:-$agent_basename}" | escape_json_string)" \
    "$(printf '%s' "${agent_desc:-AI Agent specialist}" | escape_json_string)" \
    "$(printf '%s' "$agent_basename.md" | escape_json_string)"
}

# Read one line of input into the named variable, tolerating a stdin that
# cannot answer.
#
# Under 'set -euo pipefail' a bare 'read' that reaches EOF returns 1, which
# aborts the whole script with no diagnostic. Guarding each prompt lets CI and
# direct invocations with redirected stdin use the non-interactive defaults.
#
# Prompting is attempted only when stdin is a terminal. Reading from a
# non-terminal stdin would consume unrelated caller input. Callers that need an
# unattended answer should pass it positionally instead (e.g. 'setup.sh none').
#
# Returns non-zero when no answer could be read; the caller supplies the
# default that fits its own context.
prompt_for() {
  local var_name="$1" message="$2" reply

  [ -t 0 ] || return 1
  read -rp "$message" reply || return 1

  printf -v "$var_name" '%s' "$reply"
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
INSTALL_BEADS=false
INSTALL_REVIEW_TOOLS=false
INSTALL_SECURITY_TOOLS=false
INSTALL_OPEN_CODE_REVIEW=false
WITH_SERENA=false
INSTALL_SERENA=false
INSTALL_CODEBASE_MEMORY=false
WITH_CODEBASE_MEMORY=false
INSTALL_MEMPALACE=false
WITH_MEMPALACE=false
INSTALL_TOKENECONOMIZER=false
WITH_TOKENECONOMIZER=false
INSTALL_HUMAN_OVERSIGHT_TOOLS=false
ORDINARY_SETUP_OPTION=false
MEMPALACE_VERSION="3.12.0+grimoire.1"
OVERSIGHT_ARGS=()
if [ "${1-}" = oversight ]; then
  if [ "$#" -lt 3 ]; then
    echo "Usage: setup.sh oversight {fetch|install|remove} {all|floorplan,hunk,archify} [--only=CLIS | --skip=CLIS]" >&2
    exit 2
  fi
  OVERSIGHT_ARGS=("$2" "$3")
  shift 3
fi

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
    claude | codex | opencode | pi | poly) normalized="$name" ;;
    *)
      echo "Error: unknown CLI '$name'." >&2
      echo "Valid names: claude, antigravity (alias: agy), codex, opencode, pi, poly" >&2
      exit 1
      ;;
    esac
    CLI_LIST_RESULT+=("$normalized")
  done
}

POSITIONAL_ARGS=()
while [ $# -gt 0 ]; do
  if [ "${#OVERSIGHT_ARGS[@]}" -gt 0 ]; then
    case "$1" in
      --only | --only=* | --skip | --skip=*) ;;
      *) echo "Error: oversight accepts only --only or --skip after the tool list." >&2; exit 2 ;;
    esac
  fi
  case "$1" in
    --only | --only=* | --skip | --skip=* | --install-human-oversight-tools | --) ;;
    --*) ORDINARY_SETUP_OPTION=true ;;
  esac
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
  --install-beads)
    INSTALL_BEADS=true
    shift
    ;;
  --install-review-tools)
    INSTALL_REVIEW_TOOLS=true
    INSTALL_OPEN_CODE_REVIEW=true
    shift
    ;;
  --install-open-code-review)
    INSTALL_OPEN_CODE_REVIEW=true
    shift
    ;;
  --install-security-tools)
    INSTALL_SECURITY_TOOLS=true
    shift
    ;;
  --with-serena)
    WITH_SERENA=true
    shift
    ;;
  --install-code-intelligence-tools)
    INSTALL_SERENA=true
    INSTALL_CODEBASE_MEMORY=true
    WITH_CODEBASE_MEMORY=true
    WITH_SERENA=true
    shift
    ;;
  --install-serena)
    INSTALL_SERENA=true
    shift
    ;;
  --install-codebase-memory)
    INSTALL_CODEBASE_MEMORY=true
    shift
    ;;
  --with-codebase-memory)
    WITH_CODEBASE_MEMORY=true
    shift
    ;;
  --install-mempalace)
    INSTALL_MEMPALACE=true
    shift
    ;;
  --with-mempalace)
    WITH_MEMPALACE=true
    shift
    ;;
  --install-tokeneconomizer)
    INSTALL_TOKENECONOMIZER=true
    shift
    ;;
  --with-tokeneconomizer)
    WITH_TOKENECONOMIZER=true
    shift
    ;;
  --install-human-oversight-tools)
    INSTALL_HUMAN_OVERSIGHT_TOOLS=true
    shift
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

if [ "$INSTALL_HUMAN_OVERSIGHT_TOOLS" = true ]; then
  if [ "$ORDINARY_SETUP_OPTION" = true ] || [ "$#" -gt 1 ] || [ "${1-none}" != none ]; then
    echo "Error: --install-human-oversight-tools accepts --only or --skip and optional 'none'. Run ordinary setup separately." >&2
    exit 2
  fi
  OVERSIGHT_ARGS=(install all)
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

# Run a callback for each installed client admitted by --only/--skip.
for_selected_client() {
  local callback="$1" selected_cli
  for selected_cli in codex claude antigravity opencode pi poly; do
    cli_enabled "$selected_cli" || continue
    client_present "$selected_cli" || continue
    "$callback" "$selected_cli"
  done
}

if [ "${#OVERSIGHT_ARGS[@]}" -gt 0 ]; then
  oversight_clients=()
  select_oversight_client() { oversight_clients+=(--client "$1"); }
  if [ "${OVERSIGHT_ARGS[0]}" = remove ]; then
    # Skill links can be removed after the harness binary has been uninstalled.
    for oversight_client in codex claude antigravity opencode pi poly; do
      if cli_enabled "$oversight_client"; then
        select_oversight_client "$oversight_client"
      fi
    done
  elif [ "${OVERSIGHT_ARGS[0]}" = install ]; then
    for_selected_client select_oversight_client
  fi
  if ! command -v python3 &>/dev/null ||
    ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))'; then
    echo "Error: oversight setup requires Python 3.10 or newer." >&2
    exit 1
  fi
  exec python3 "$PROJECT_ROOT/plugins/install-human-oversight.py" \
    "${OVERSIGHT_ARGS[@]}" ${oversight_clients[@]+"${oversight_clients[@]}"}
fi

note_selected_cli_found() {
  SELECTED_CLI_FOUND=true
}

report_no_selected_cli() {
  if [ "${#ONLY_CLIS[@]}" -gt 0 ]; then
    echo "Error: none of the selected CLIs (${ONLY_CLIS[*]}) were found in PATH." >&2
  elif [ "${#SKIP_CLIS[@]}" -gt 0 ]; then
    echo "Error: no supported Agent CLI found in PATH after skipping ${SKIP_CLIS[*]}." >&2
  else
    echo "Error: No supported Agent CLI (claude, agy, codex, opencode, pi, poly) found in PATH." >&2
    echo "Please install at least one supported CLI to link these skills." >&2
  fi
}

if [ "${#ONLY_CLIS[@]}" -gt 0 ]; then
  echo "Configuring only: ${ONLY_CLIS[*]}"
elif [ "${#SKIP_CLIS[@]}" -gt 0 ]; then
  echo "Skipping: ${SKIP_CLIS[*]}"
fi
# Warn before any prompt or install when the profile is already linked.
if cli_enabled poly; then
  poly_profile_writable || :
fi

# --- 1. Check Prerequisites ---
# Every check runs before the personality prompt and before any install or
# write, so a missing tool stops setup before it changes anything.

# A disconnect still runs without a selected CLI, so a user who removed every
# CLI can clean up the files setup left behind.
case "${1-}" in
  disconnect | --disconnect-soul) ;;
  *)
    SELECTED_CLI_FOUND=false
    for_selected_client note_selected_cli_found
    if [ "$SELECTED_CLI_FOUND" = false ]; then
      report_no_selected_cli
      exit 1
    fi
    ;;
esac

if cli_enabled claude && command -v claude &>/dev/null; then
  if ! command -v python3 &>/dev/null || ! python3 -c '' &>/dev/null; then
    echo "Error: Claude setup requires python3 to merge the prompt hook into settings.json." >&2
    exit 1
  fi
fi

# Antigravity's prompt hook is a Python script, installed by one. Check before
# the first write, as for Claude.
if cli_enabled antigravity && command -v agy &>/dev/null; then
  if ! command -v python3 &>/dev/null || ! python3 -c '' &>/dev/null; then
    echo "Error: Antigravity setup requires python3 to install and run the prompt hook." >&2
    exit 1
  fi
fi

if cli_enabled codex && command -v codex &>/dev/null; then
  if ! command -v python3 &>/dev/null || ! python3 -c 'import tomllib' &>/dev/null; then
    echo "Error: Codex setup requires Python 3.11 or newer to configure permission defaults." >&2
    exit 1
  fi
fi

if [ "$WITH_SERENA" = true ] || [ "$INSTALL_SERENA" = true ]; then
  if ! command -v python3 &>/dev/null || ! python3 -c 'import tomllib' &>/dev/null; then
    echo "Error: Serena setup requires Python 3.11 or newer." >&2
    exit 1
  fi
  if [ "$INSTALL_SERENA" = true ]; then
    if ! command -v uv &>/dev/null || ! command -v git &>/dev/null; then
      echo "Error: --install-serena and --install-code-intelligence-tools require uv and Git in PATH." >&2
      exit 1
    fi
  elif ! command -v uvx &>/dev/null; then
    echo "Error: --with-serena requires Python 3.11+ and uvx. Install uv and rerun setup." >&2
    exit 1
  fi
fi

if [ "$INSTALL_CODEBASE_MEMORY" = true ] || [ "$WITH_CODEBASE_MEMORY" = true ]; then
  if ! command -v python3 &>/dev/null || ! python3 -c 'import tomllib' &>/dev/null; then
    echo "Error: codebase-memory setup requires Python 3.11 or newer." >&2
    exit 1
  fi
  if [ "$INSTALL_CODEBASE_MEMORY" = false ]; then
    CODEBASE_MEMORY_SERVER="$(command -v codebase-memory-mcp || true)"
    if [ -z "$CODEBASE_MEMORY_SERVER" ] || ! python3 "$PROJECT_ROOT/mcp/install-codebase-memory.py" --check "$CODEBASE_MEMORY_SERVER"; then
      echo "Error: --with-codebase-memory requires the pinned codebase-memory-mcp in PATH." >&2
      echo "  Install it separately, or add --install-codebase-memory." >&2
      exit 1
    fi
  fi
fi

verify_mempalace() {
  [ -x "$1" ] && [ -x "$2" ] &&
    [ "$("$1" --version 2>/dev/null)" = "MemPalace $MEMPALACE_VERSION" ]
}

if [ "$INSTALL_MEMPALACE" = true ] || [ "$WITH_MEMPALACE" = true ]; then
  if ! command -v python3 &>/dev/null || ! python3 -c 'import tomllib' &>/dev/null; then
    echo "Error: MemPalace setup requires Python 3.11 or newer." >&2
    exit 1
  fi
  if [ "$INSTALL_MEMPALACE" = true ]; then
    if ! command -v uv &>/dev/null; then
      echo "Error: --install-mempalace requires uv in PATH." >&2
      exit 1
    fi
  else
    MEMPALACE_CLI="$(command -v mempalace || true)"
    MEMPALACE_SERVER="$(command -v mempalace-mcp || true)"
    if ! verify_mempalace "$MEMPALACE_CLI" "$MEMPALACE_SERVER"; then
      echo "Error: --with-mempalace requires MemPalace $MEMPALACE_VERSION and mempalace-mcp in PATH." >&2
      echo "  Install them separately, or add --install-mempalace." >&2
      exit 1
    fi
  fi
fi

if [ "$WITH_SERENA" = true ] || [ "$WITH_CODEBASE_MEMORY" = true ] || [ "$WITH_MEMPALACE" = true ]; then
  if cli_enabled pi && command -v pi &>/dev/null; then
    if ! PI_MCP_HELP=$(pi mcp --help 2>&1) || [[ "$PI_MCP_HELP" != *'mcp add'* ]]; then
      echo "Error: Pi needs native MCP support for optional MCP setup. Update Pi and rerun setup." >&2
      exit 1
    fi
  fi
fi

check_tokeneconomizer_client() {
  python3 "$PROJECT_ROOT/plugins/install-tokeneconomizer.py" --check-client "$1"
}

if [ "$INSTALL_TOKENECONOMIZER" = true ] || [ "$WITH_TOKENECONOMIZER" = true ]; then
  if ! command -v python3 &>/dev/null ||
    ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 10))'; then
    echo "Error: TokenEconomizer setup requires Python 3.10 or newer." >&2
    exit 1
  fi
  if [ "$INSTALL_TOKENECONOMIZER" = true ]; then
    if ! command -v git &>/dev/null; then
      echo "Error: --install-tokeneconomizer requires Git in PATH." >&2
      exit 1
    fi
  elif ! python3 "$PROJECT_ROOT/plugins/install-tokeneconomizer.py" --check; then
    echo "  Add --install-tokeneconomizer to install the pinned bundle first." >&2
    exit 1
  fi
  if [ "$WITH_TOKENECONOMIZER" = true ]; then
    for_selected_client check_tokeneconomizer_client
  fi
fi

if [ "$INSTALL_BEADS" = true ] && ! command -v npm &>/dev/null; then
  echo "Error: --install-beads requires npm in PATH." >&2
  exit 1
fi

verify_ocr_git() {
  local git_version

  git_version="$(git --version 2>/dev/null)" || return 1
  [[ "$git_version" =~ ^git\ version\ ([0-9]+)\.([0-9]+) ]] || return 1
  (( BASH_REMATCH[1] > 2 || (BASH_REMATCH[1] == 2 && BASH_REMATCH[2] >= 41) ))
}

verify_ocr_node() {
  local node_version

  node_version="$(node --version 2>/dev/null)" || return 1
  [[ "$node_version" =~ ^v([0-9]+)\. ]] || return 1
  (( BASH_REMATCH[1] >= 14 ))
}

if [ "$INSTALL_OPEN_CODE_REVIEW" = true ]; then
  if ! command -v npm &>/dev/null; then
    echo "Error: Installing Open Code Review requires npm in PATH." >&2
    exit 1
  fi
  if ! verify_ocr_node; then
    echo "Error: Open Code Review requires Node.js >= 14 in PATH." >&2
    exit 1
  fi
  if ! verify_ocr_git; then
    echo "Error: Open Code Review requires Git >= 2.41 in PATH." >&2
    exit 1
  fi
fi

if [ "$INSTALL_REVIEW_TOOLS" = true ] && ! command -v uv &>/dev/null; then
  echo "Error: --install-review-tools requires uv to install Semgrep, Ruff, and Bandit in isolated environments." >&2
  echo "  Install uv from https://docs.astral.sh/uv/ and rerun setup." >&2
  exit 1
fi

if [ "$INSTALL_SECURITY_TOOLS" = true ]; then
  if ! command -v python3 &>/dev/null ||
    ! python3 -c 'import sys; sys.exit(sys.version_info < (3, 8))'; then
    echo "Error: --install-security-tools requires Python 3.8 or newer." >&2
    exit 1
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
SOUL_REQUESTED_DISCONNECT=false
# Instruction files setup left alone because it does not own them, counted
# across soul activation and 'none' refreshes for the final summary.
PRESERVED_INSTRUCTIONS=0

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
      SOUL_REQUESTED_DISCONNECT=true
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
elif [ ! -t 0 ]; then
  # No personality argument and nobody to ask. Leaving the existing
  # configuration alone is the same outcome as an explicit 'none', and is the
  # only safe default: this runs before any linking, so guessing a personality
  # here would rewrite every global instructions file unattended.
  echo "No personality given and no interactive terminal; leaving the current personality unchanged."
  echo "  Pass a name to choose one unattended (e.g. 'setup.sh faolan'), or 'none' to silence this."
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

  # A terminal can still yield no answer (Ctrl-D), so the read is guarded too.
  choice=""
  prompt_for choice "Enter choice (1-$LAST_CHOICE): " || printf '\n'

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

# --- 3. Install Optional Tools ---
# Each install runs only when its flag requests it. The detection that follows
# an install runs on every setup.

# 3.1 Code intelligence runtimes
if [ "$INSTALL_SERENA" = true ]; then
  SERENA_BIN_DIR="$HOME/.local/bin"
  python3 "$PROJECT_ROOT/mcp/install-serena.py" --install "$(command -v uv)" --bin-dir "$SERENA_BIN_DIR"
  SERENA_SERVER="$SERENA_BIN_DIR/serena"
  case ":$PATH:" in
  *":$SERENA_BIN_DIR:"*) ;;
  *) echo "  Add $SERENA_BIN_DIR to PATH before using Serena in a new shell." ;;
  esac
fi
if [ "$INSTALL_CODEBASE_MEMORY" = true ]; then
  CODEBASE_MEMORY_BIN_DIR="$HOME/.local/bin"
  python3 "$PROJECT_ROOT/mcp/install-codebase-memory.py" --install "$CODEBASE_MEMORY_BIN_DIR"
  CODEBASE_MEMORY_SERVER="$CODEBASE_MEMORY_BIN_DIR/codebase-memory-mcp"
  case ":$PATH:" in
  *":$CODEBASE_MEMORY_BIN_DIR:"*) ;;
  *) echo "  Add $CODEBASE_MEMORY_BIN_DIR to PATH before using codebase-memory in a new shell." ;;
  esac
fi

# 3.2 Optional integration (Beads/bd)
#
# Strand Weaver is one optional skill in the catalog. Setup must not perform a
# global network install merely because that skill is present. Users who want
# the convenience can authorize it explicitly with --install-beads.
# Suppress reporting during setup, including install hooks and capability
# checks. The persistent user preference is saved with `bd metrics off` below.
export BD_DISABLE_METRICS=true

verify_beads_cli() {
  local command_name

  bd version &>/dev/null || return 1
  for command_name in where prime ready show update close; do
    bd "$command_name" --help &>/dev/null || return 1
  done
}

if [ "$INSTALL_BEADS" = true ]; then
  echo "Installing or updating the optional Beads CLI (explicitly requested)..."
  if ! npm install -g @beads/bd; then
    echo "Error: Failed to install Beads. See https://github.com/gastownhall/beads" >&2
    exit 1
  fi
  hash -r
fi

if command -v bd &>/dev/null; then
  if verify_beads_cli; then
    if ! bd metrics off; then
      echo "Error: Could not disable Beads usage metrics. Update Beads or repair its user configuration and rerun setup." >&2
      exit 1
    fi
    echo "Beads usage metrics disabled."
    echo "Detected compatible Beads CLI: $(bd version)"
  elif [ "$INSTALL_BEADS" = true ]; then
    echo "Error: The requested Beads install completed, but 'bd' is still incompatible or unhealthy in PATH." >&2
    echo "  Check npm's global bin directory and command resolution, then rerun setup." >&2
    exit 1
  else
    echo "Warning: A 'bd' executable exists but does not provide the commands Strand Weaver requires." >&2
    echo "  Strand Weaver will refuse activation until Beads is repaired or updated." >&2
  fi
elif [ "$INSTALL_BEADS" = true ]; then
  echo "Error: The requested Beads install completed, but 'bd' is not available in PATH." >&2
  echo "  Add npm's global bin directory to PATH, then rerun setup." >&2
  exit 1
else
  echo "Optional: Beads is not installed; all other skills will still be configured."
  echo "  To enable Strand Weaver, rerun with --install-beads or install Beads separately."
fi

# 3.3 Optional reviewer tools
#
# These versions make an explicit setup run repeatable. ESLint remains local to
# each JavaScript project, and golangci-lint keeps its upstream binary install
# path; installing either globally here would bypass the project's selected
# version or use an upstream-rejected source build.
SEMGREP_VERSION="1.174.0"
RUFF_VERSION="0.16.4"
BANDIT_VERSION="1.9.4"
GOVULNCHECK_VERSION="v1.7.0"

verify_python_review_tools() {
  semgrep --version &>/dev/null &&
    ruff --version &>/dev/null &&
    bandit --version &>/dev/null
}

if [ "$INSTALL_REVIEW_TOOLS" = true ]; then
  REVIEW_TOOL_BIN_DIR="$HOME/.local/bin"
  REVIEW_TOOL_BIN_WAS_ON_PATH=false
  case ":$PATH:" in
  *":$REVIEW_TOOL_BIN_DIR:"*) REVIEW_TOOL_BIN_WAS_ON_PATH=true ;;
  esac
  mkdir -p "$REVIEW_TOOL_BIN_DIR"

  echo "Installing supported reviewer tools (explicitly requested)..."
  for review_package in \
    "semgrep==$SEMGREP_VERSION" \
    "ruff==$RUFF_VERSION" \
    "bandit==$BANDIT_VERSION"; do
    if ! UV_TOOL_BIN_DIR="$REVIEW_TOOL_BIN_DIR" uv tool install --upgrade "$review_package"; then
      echo "Error: Failed to install reviewer package '$review_package' with uv." >&2
      exit 1
    fi
  done

  PATH="$REVIEW_TOOL_BIN_DIR:$PATH"
  export PATH
  hash -r
  if ! verify_python_review_tools; then
    echo "Error: Reviewer package installation completed, but Semgrep, Ruff, or Bandit is not usable from $REVIEW_TOOL_BIN_DIR." >&2
    exit 1
  fi

  GOVULNCHECK_INSTALLED=false
  if command -v go &>/dev/null; then
    if ! GOBIN="$REVIEW_TOOL_BIN_DIR" go install "golang.org/x/vuln/cmd/govulncheck@$GOVULNCHECK_VERSION"; then
      echo "Error: Failed to install govulncheck with Go." >&2
      exit 1
    fi
    hash -r
    if ! govulncheck -version &>/dev/null; then
      echo "Error: govulncheck installation completed, but the command is not usable from $REVIEW_TOOL_BIN_DIR." >&2
      exit 1
    fi
    GOVULNCHECK_INSTALLED=true
  else
    echo "  Skipped govulncheck because Go is not installed."
  fi

  echo "  Installed Semgrep, Ruff, and Bandit into $REVIEW_TOOL_BIN_DIR."
  if [ "$GOVULNCHECK_INSTALLED" = true ]; then
    echo "  Installed govulncheck into $REVIEW_TOOL_BIN_DIR."
  fi
  echo "  ESLint remains project-local; install it through each JavaScript project's package manager."
  echo "  Install golangci-lint with its official binary or package-manager method."
  if [ "$REVIEW_TOOL_BIN_WAS_ON_PATH" = false ]; then
    echo "  Ensure $REVIEW_TOOL_BIN_DIR is present in PATH for future sessions."
  fi
fi

# 3.4 Optional Open Code Review delegation
OPEN_CODE_REVIEW_VERSION="1.12.9"

verify_ocr_cli() {
  local ocr_version

  ocr_version="$(ocr version 2>/dev/null)" || return 1
  [[ "$ocr_version" == open-code-review\ v* ]] || return 1
  ocr delegate preview --help &>/dev/null &&
    ocr delegate rule --help &>/dev/null
}

OCR_RULES_SRC="$PROJECT_ROOT/open-code-review"
OCR_HOME="$HOME/.opencodereview"

# OCR reads global rules from ~/.opencodereview/rule.json and resolves the rule
# file paths in it relative to that directory, so both entries are linked there.
# A real file or directory at either path is the user's own configuration.
# Preserve it and link neither, so the two never mix.
link_ocr_rules() {
  local name

  if [ -e "$OCR_HOME" ] && [ ! -d "$OCR_HOME" ]; then
    echo "Warning: Open Code Review rules not linked; $OCR_HOME is not a directory." >&2
    return 0
  fi
  for name in rule.json rules; do
    if [ -e "$OCR_HOME/$name" ] && [ ! -L "$OCR_HOME/$name" ]; then
      echo "Warning: Open Code Review rules not linked; preserving existing path: $OCR_HOME/$name" >&2
      echo "  Move that path aside and rerun setup to install: $OCR_RULES_SRC" >&2
      return 0
    fi
  done

  mkdir -p "$OCR_HOME"
  for name in rule.json rules; do
    ln -sfnv "$OCR_RULES_SRC/$name" "$OCR_HOME/$name"
  done
}

if [ "$INSTALL_OPEN_CODE_REVIEW" = true ]; then
  echo "Installing Open Code Review $OPEN_CODE_REVIEW_VERSION (explicitly requested)..."
  if ! npm install -g "@alibaba-group/open-code-review@$OPEN_CODE_REVIEW_VERSION"; then
    echo "Error: Failed to install Open Code Review. See https://github.com/alibaba/open-code-review" >&2
    exit 1
  fi
  hash -r
fi

if command -v ocr &>/dev/null; then
  if verify_ocr_git && verify_ocr_cli; then
    echo "Detected compatible Open Code Review CLI for delegation: $(ocr version)"
    link_ocr_rules
  elif [ "$INSTALL_OPEN_CODE_REVIEW" = true ]; then
    echo "Error: The requested Open Code Review install completed, but 'ocr' is incompatible or unhealthy in PATH." >&2
    echo "  Check npm's global bin directory, command resolution, and Git >= 2.41, then rerun setup." >&2
    exit 1
  else
    echo "Warning: Open Code Review delegation is unavailable; check 'ocr' capabilities and Git >= 2.41." >&2
    echo "  The reviewer will continue with its existing checks and semantic review." >&2
  fi
elif [ "$INSTALL_OPEN_CODE_REVIEW" = true ]; then
  echo "Error: The requested Open Code Review install completed, but 'ocr' is not available in PATH." >&2
  echo "  Add npm's global bin directory to PATH, then rerun setup." >&2
  exit 1
else
  echo "Optional: Open Code Review is not installed; the reviewer remains available."
  echo "  Install with --install-review-tools, or use --install-open-code-review for OCR alone."
fi

# 3.5 Optional security tools
if [ "$INSTALL_SECURITY_TOOLS" = true ]; then
  SECURITY_TOOL_BIN_DIR="$HOME/.local/bin"
  SECURITY_TOOL_BIN_WAS_ON_PATH=false
  case ":$PATH:" in
  *":$SECURITY_TOOL_BIN_DIR:"*) SECURITY_TOOL_BIN_WAS_ON_PATH=true ;;
  esac
  echo "Installing the optional Gitleaks scanner (explicitly requested)..."
  if ! python3 "$PROJECT_ROOT/security/install-gitleaks.py" "$SECURITY_TOOL_BIN_DIR"; then
    echo "Error: Failed to install Gitleaks." >&2
    exit 1
  fi
  PATH="$SECURITY_TOOL_BIN_DIR:$PATH"
  export PATH
  hash -r
  if [ "$SECURITY_TOOL_BIN_WAS_ON_PATH" = false ]; then
    echo "  Add $SECURITY_TOOL_BIN_DIR to PATH before using Gitleaks in a new shell."
  fi
elif ! command -v gitleaks &>/dev/null; then
  echo "Optional: Gitleaks is not installed; project secret scanners can still be used."
  echo "  Install with --install-security-tools, or provide your project's existing scanner."
fi

# 3.6 Optional MemPalace runtime
if [ "$INSTALL_MEMPALACE" = true ]; then
  MEMPALACE_BIN_DIR="$HOME/.local/bin"
  MEMPALACE_CLI="$MEMPALACE_BIN_DIR/mempalace"
  MEMPALACE_SERVER="$MEMPALACE_BIN_DIR/mempalace-mcp"
  if verify_mempalace "$MEMPALACE_CLI" "$MEMPALACE_SERVER"; then
    echo "MemPalace $MEMPALACE_VERSION already installed: $MEMPALACE_BIN_DIR"
  else
    echo "Installing MemPalace $MEMPALACE_VERSION (explicitly requested)..."
    MEMPALACE_WHEEL="$(python3 "$PROJECT_ROOT/mcp/build-mempalace.py")"
    if ! UV_TOOL_BIN_DIR="$MEMPALACE_BIN_DIR" uv tool install --upgrade \
      --python "$(command -v python3)" --no-python-downloads \
      --default-index https://pypi.org/simple "$MEMPALACE_WHEEL"; then
      echo "Error: Failed to install MemPalace with uv." >&2
      exit 1
    fi
    if ! verify_mempalace "$MEMPALACE_CLI" "$MEMPALACE_SERVER"; then
      echo "Error: MemPalace installation did not provide the expected CLI and MCP executable." >&2
      exit 1
    fi
  fi
  case ":$PATH:" in
  *":$MEMPALACE_BIN_DIR:"*) ;;
  *) echo "  Add $MEMPALACE_BIN_DIR to PATH before using MemPalace in a new shell." ;;
  esac
  PATH="$MEMPALACE_BIN_DIR:$PATH"
  export PATH
  hash -r
fi

# 3.7 Optional TokenEconomizer runtime, without client registration or learned state.
if [ "$INSTALL_TOKENECONOMIZER" = true ]; then
  python3 "$PROJECT_ROOT/plugins/install-tokeneconomizer.py" --install
fi

# --- 4. Apply Personality ---

# Install the selected soul into one row of the SOUL_* tables, honouring
# --only/--skip. Takes the row index. Claude gets an import wrapper so its
# turn-level skill policy stays separate from the shared soul source.
#
# Rows are gated on selection, not on whether the CLI is installed, so an
# unnarrowed run writes every row. Only --only/--skip keep a run from creating
# ~/.config/opencode and friends for CLIs the user does not have.
#
# Setup replaces only what it owns: its own wrapper, a link to one of this
# repository's souls, or a missing or empty file. Any other file holds the
# user's instructions, so it is preserved and reported, the same as a 'none'
# run does.
link_soul_for() {
  local index="$1"
  local cli="${SOUL_CLIS[index]}"
  local label="${SOUL_LABELS[index]}"
  local target="${SOUL_TARGETS[index]}"

  if ! soul_row_enabled "$cli"; then
    echo "  Skipping $label personality link (not selected)."
    return 0
  fi

  if ! is_project_soul_config "$index" && ! is_adoptable_instructions_path "$target"; then
    echo "Warning: $label personality not linked; preserving existing instructions: $target" >&2
    if [ "$cli" = claude ]; then
      echo "  Add this import to enable the personality: @$SOUL_SRC" >&2
      print_claude_rules_hint >&2
    else
      echo "  Append this file to enable the personality: $SOUL_SRC" >&2
      echo "  Or move that path aside and rerun setup to install the managed file." >&2
    fi
    PRESERVED_INSTRUCTIONS=$((PRESERVED_INSTRUCTIONS + 1))
    return 0
  fi

  make_agent_home "$(dirname "$target")"
  if [ -L "$target" ] || [ -f "$target" ]; then
    echo "  Updating existing $label personality link..."
  fi
  if [ "$cli" = claude ]; then
    write_claude_wrapper "$target" "$SOUL_SRC"
  elif [ "$cli" = codex ]; then
    write_copy_wrapper "$target" "$CODEX_WRAPPER_MARKER" "$SOUL_SRC"
  elif [ "$cli" = antigravity ]; then
    write_copy_wrapper "$target" "$ANTIGRAVITY_WRAPPER_MARKER" "$SOUL_SRC"
  elif [ "$cli" = pi ] || [ "$cli" = poly ]; then
    write_copy_wrapper "$target" "$PI_WRAPPER_MARKER" "$SOUL_SRC"
  elif [ "$cli" = all ]; then
    write_copy_wrapper "$target" "$SHARED_WRAPPER_MARKER" "$SOUL_SRC"
  else
    ln -sfv "$SOUL_SRC" "$target"
  fi
  SOUL_ROWS_LINKED=$((SOUL_ROWS_LINKED + 1))
}

if [ "$SOUL_ACTION" = "activate" ]; then
  SOUL_SRC="$SOULS_DIR/$SELECTED_SOUL.md"
  SOUL_ROWS_LINKED=0
  echo "Activating primary personality globally: $SELECTED_SOUL"

  for soul_index in "${!SOUL_TARGETS[@]}"; do
    link_soul_for "$soul_index"
  done

  if [ "$SOUL_ROWS_LINKED" -eq 0 ]; then
    echo "Warning: $SOUL_SRC was not linked; setup preserved every selected instructions file." >&2
  elif [ "$PRESERVED_INSTRUCTIONS" -gt 0 ]; then
    echo "  Linked $SOUL_SRC where setup manages the instructions file."
  else
    echo "  Successfully linked $SOUL_SRC as the global primary personality."
  fi
elif [ "$SOUL_ACTION" = "disconnect" ]; then
  echo "Disconnecting project soul links..."
  disconnect_project_souls
  echo "  Successfully disconnected project soul links."
elif [ "$SOUL_REQUESTED_DISCONNECT" = false ]; then
  # The shared file belongs to no CLI, so no CLI block below refreshes it. Keep
  # a managed copy current and upgrade a soul link from an older setup. Unlike
  # the per-CLI files, an absent one stays absent: only soul activation creates
  # it.
  SHARED_WRAPPER_PATH="$HOME/.agents/AGENTS.md"
  if is_project_copy_wrapper "$SHARED_WRAPPER_PATH" "$SHARED_WRAPPER_MARKER" ||
    is_project_soul_link "$SHARED_WRAPPER_PATH"; then
    refresh_copy_wrapper "shared AGENTS.md" "$SHARED_WRAPPER_PATH" "$SHARED_WRAPPER_MARKER"
  fi
fi
if soul_row_enabled antigravity; then
  migrate_gemini_wrapper
fi

# --- 5. Configure CLIs ---
# TODO: Support project-local .agents/skills discovery for better cross-agent
# compatibility without explicit per-CLI linking.
LINKED_ANY=false
SKIPPED_SKILLS=0

# 5.0 Shared skills. Runs before the CLI blocks, which remove their old links
# only for skills the shared folder holds.
if uses_shared_skills && [ -d "$SKILLS_DIR" ]; then
  echo "Linking skills to ~/.agents/skills..."
  link_skills_into "$SHARED_SKILLS_DIR"
fi

# 5.1 Codex CLI
if cli_enabled codex && command -v codex &>/dev/null; then
  echo "Configuring Codex CLI..."
  python3 "$PROJECT_ROOT/codex/configure-permissions.py"

  # Codex reads one global file and can't import others, so the baseline and
  # authority policy reach it only through the generated wrapper.
  if [ "$SOUL_ACTION" = none ] && [ "$SOUL_REQUESTED_DISCONNECT" = false ]; then
    refresh_copy_wrapper Codex "$HOME/.codex/AGENTS.md" "$CODEX_WRAPPER_MARKER"
  fi

  # Codex adds a UserPromptSubmit hook's output to the prompt as developer
  # context, the same way Claude does, so it gets Claude's hook. Codex runs a
  # new or changed hook only after the user trusts it.
  python3 "$PROJECT_ROOT/shared/install-prompt-hook.py" \
    "$HOME/.codex/hooks.json" "$SKILLS_DIR/unslop/SKILL.md"
  echo "  Codex: review and trust the unslop prompt hook with /hooks before it can run."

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

        write_generated_file "$HOME/.codex/agents/$agent_basename.toml" <<EOF
$GENERATED_FILE_MARKER agents/$agent_basename.md
name = "$escaped_name"
description = "$escaped_desc"
developer_instructions = """
$escaped_prompt
"""
EOF
        LINKED_ANY=true
      fi
    done
    prune_retired_generated_files "$HOME/.codex/agents" agents .toml
  fi

  install_command_skills "$HOME/.codex/skills"
fi

# 5.2 Claude Code (Anthropic)
if cli_enabled claude && command -v claude &>/dev/null; then
  echo "Configuring Claude Code..."

  # Claude reads the baseline's code navigation rule and still greps, so
  # every prompt repeats it after unslop.
  python3 "$PROJECT_ROOT/shared/install-prompt-hook.py" \
    "$HOME/.claude/settings.json" "$SKILLS_DIR/unslop/SKILL.md" \
    "$PROJECT_ROOT/claude/prompt-reminders.md"

  # 5.2.1 Link Skills to ~/.claude/skills
  if [ -d "$SKILLS_DIR" ]; then
    echo "  Linking skills to ~/.claude/skills..."
    link_skills_into "$HOME/.claude/skills"
  fi

  # A soul is optional, but the turn-level skill policy is not. An empty regular
  # CLAUDE.md has no instructions to preserve, so setup can adopt it. Preserve a
  # non-empty file or an unrelated symlink under the 'none' contract; the user
  # can add the printed import themselves. Direct soul links from older setup
  # versions are safe to upgrade because the wrapper imports the same soul.
  if [ "$SOUL_ACTION" = none ] && [ "$SOUL_REQUESTED_DISCONNECT" = false ]; then
    CLAUDE_WRAPPER_PATH="$HOME/.claude/CLAUDE.md"
    if is_project_claude_wrapper; then
      upgrade_claude_wrapper "$CLAUDE_WRAPPER_PATH"
    elif is_project_soul_link "$CLAUDE_WRAPPER_PATH"; then
      EXISTING_CLAUDE_SOUL="$(readlink "$CLAUDE_WRAPPER_PATH")"
      write_claude_wrapper "$CLAUDE_WRAPPER_PATH" "$EXISTING_CLAUDE_SOUL"
    elif is_adoptable_instructions_path "$CLAUDE_WRAPPER_PATH"; then
      write_claude_wrapper "$CLAUDE_WRAPPER_PATH"
    else
      echo "  Preserving existing Claude instructions: $CLAUDE_WRAPPER_PATH"
      echo "  Add this import to enable the engineering baseline: @$BASELINE_POLICY"
      echo "  Add this import to enable the skill policy: @$CLAUDE_SKILL_POLICY"
      echo "  Add this import to enable the authority policy: @$AUTHORITY_POLICY"
      print_claude_rules_hint
      PRESERVED_INSTRUCTIONS=$((PRESERVED_INSTRUCTIONS + 1))
    fi
  fi

  # 5.2.2 Install Agents for Claude (Expects ~/.claude/agents/{name}.md)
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
        denied_tools=$(denied_native_tools "$agent_file" "$CLAUDE_TOOL_MAP" | paste -sd, - | sed 's/,/, /g')

        {
          echo "---"
          echo "name: \"$escaped_agent_name\""
          echo "description: \"$escaped_agent_desc\""
          echo "$GENERATED_FILE_MARKER agents/$agent_basename.md"
          if [ -n "$denied_tools" ]; then
            echo "disallowedTools: $denied_tools"
          fi
          echo "---"
          printf '%s\n' "$agent_prompt"
        } | write_generated_file "$HOME/.claude/agents/$agent_basename.md"
        LINKED_ANY=true
      fi
    done
    prune_retired_generated_files "$HOME/.claude/agents" agents .md
  fi

  # 5.2.3 Install Commands for Claude (Expects ~/.claude/commands/{name}.md)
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

        cmd_prompt=$(extract_command_prompt "$cmd_file")

        # Pre-approve only the exact dynamic-context commands declared in the
        # prompt. A trailing wildcard would also authorize arbitrary variants
        # of each command for the rest of the invocation turn.
        #
        # Read from $cmd_prompt, not the file: only the prompt block becomes the
        # command, so only it should widen the grant. Scanning the whole TOML let
        # an !{...} written in a description or a comment mint a real permission
        # for a line that never runs. It also ties the grant to the exact text the
        # conversion below rewrites, so the two can no longer disagree.
        #
        # '|| true' because grep exits 1 when a command contains no injection at
        # all. Under 'pipefail' that becomes the pipeline's status, and this is a
        # plain assignment, so 'set -e' would abort the run here -- half way
        # through section 5, with skills and agents already installed and
        # Antigravity, Codex and OpenCode never reached.
        #
        # Whitespace is trimmed because permission matching uses the normalized
        # command text. Entries are later emitted as a YAML sequence, so commas
        # remain part of the command instead of being treated as separators.
        cmd_allowed_tools=$(
          { printf '%s\n' "$cmd_prompt" | grep -o '!{[^}]*}' || true; } |
            sed -e 's/^!{//' -e 's/}$//' \
              -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' |
            awk 'NF' | sort -u |
            sed -e 's/^/Bash(/' -e 's/$/)/'
        )

        cmd_prompt=$(printf '%s\n' "$cmd_prompt" | convert_command_placeholders)

        {
          echo "---"
          echo "description: \"$escaped_cmd_desc\""
          echo "$GENERATED_FILE_MARKER commands/$cmd_basename.toml"
          if [ -n "$cmd_allowed_tools" ]; then
            echo "allowed-tools:"
            while IFS= read -r allowed_tool; do
              escaped_allowed_tool=$(printf '%s' "$allowed_tool" | escape_yaml_double_quoted)
              printf '  - "%s"\n' "$escaped_allowed_tool"
            done <<<"$cmd_allowed_tools"
          fi
          echo "---"
          printf '%s\n' "$cmd_prompt"
        } | write_generated_file "$HOME/.claude/commands/$cmd_basename.md"
        LINKED_ANY=true
      fi
    done
  fi
  # Outside the guard, so the last retired command goes too.
  prune_retired_generated_files "$HOME/.claude/commands" commands .md
fi

# 5.3 Antigravity CLI (agy)
if cli_enabled antigravity && command -v agy &>/dev/null; then
  echo "Configuring Antigravity CLI (agy)..."
  if [ "$SOUL_ACTION" = none ] && [ "$SOUL_REQUESTED_DISCONNECT" = false ]; then
    refresh_copy_wrapper Antigravity "$HOME/.gemini/config/AGENTS.md" "$ANTIGRAVITY_WRAPPER_MARKER"
  fi

  AGY_AGENTS_HOME="$HOME/.gemini/config/agents"

  # Antigravity has no per-prompt hook. Its PreInvocation hook runs before
  # every model call, and the runner injects unslop on a turn's first call.
  python3 "$PROJECT_ROOT/shared/install-prompt-hook.py" --antigravity \
    "$HOME/.gemini/config/hooks.json" "$SKILLS_DIR/unslop/SKILL.md"

  # Antigravity reads the shared skills folder, linked above. An older agy
  # keeps its own folder's links, and setup refreshes them.
  unlink_skills_from "$HOME/.gemini/antigravity/skills"
  if agy_reads_shared_skills; then
    unlink_skills_from "$HOME/.gemini/antigravity-cli/skills"
  elif [ -d "$SKILLS_DIR" ]; then
    echo "  agy before $AGY_SHARED_SKILLS_VERSION does not read ~/.agents/skills."
    echo "  Linking skills to: ~/.gemini/antigravity-cli/skills"
    link_skills_into "$HOME/.gemini/antigravity-cli/skills"
  fi
  # Only the agy CLI reads this folder; the Antigravity app reads
  # ~/.gemini/antigravity/skills.
  install_command_skills "$HOME/.gemini/antigravity-cli/skills"

  # Install agents as Markdown files in the global agent folder that the
  # Antigravity CLI and app share. Antigravity rejects an agent whose tools it
  # does not know, so the tools list holds only Antigravity names.
  if [ -d "$AGENTS_DIR" ]; then
    echo "  Installing agents to: $AGY_AGENTS_HOME"
    mkdir -p "$AGY_AGENTS_HOME"
    for agent_file in "$AGENTS_DIR"/*.md; do
      if [ -f "$agent_file" ]; then
        agent_basename=$(basename "$agent_file" .md)
        agent_name=$(extract_frontmatter_value "$agent_file" "name")
        agent_desc=$(extract_frontmatter_value "$agent_file" "description")
        agent_name=${agent_name:-$agent_basename}
        agent_desc=${agent_desc:-AI Agent specialist}
        agent_prompt=$(normalize_agent_prompt "$agent_file" "antigravity")
        escaped_agent_name=$(printf '%s' "$agent_name" | escape_yaml_double_quoted)
        escaped_agent_desc=$(printf '%s' "$agent_desc" | escape_yaml_double_quoted)
        allowed_tools=$(allowed_antigravity_tools "$agent_file")
        agy_agent="$AGY_AGENTS_HOME/$agent_basename.md"
        # Antigravity documents this folder for the user's own global agents.
        # Replace only a file setup wrote.
        if { [ -e "$agy_agent" ] || [ -L "$agy_agent" ]; } &&
          [ -z "$(generated_file_source "$agy_agent")" ]; then
          echo "Warning: Antigravity agent not installed; preserving existing file: $agy_agent" >&2
          echo "  Move that file aside and rerun setup to install: $agent_file" >&2
          continue
        fi

        {
          echo "---"
          echo "name: \"$escaped_agent_name\""
          echo "description: \"$escaped_agent_desc\""
          echo "$GENERATED_FILE_MARKER agents/$agent_basename.md"
          if [ -n "$allowed_tools" ]; then
            echo "tools:"
            printf '  - %s\n' $allowed_tools
          fi
          echo "---"
          printf '%s\n' "$agent_prompt"
        } | write_generated_file "$agy_agent"
        LINKED_ANY=true
      fi
    done
    prune_retired_generated_files "$AGY_AGENTS_HOME" agents .md
  fi
fi

# 5.4 OpenCode
if cli_enabled opencode && command -v opencode &>/dev/null; then
  echo "Configuring OpenCode..."
  OPENCODE_HOME="$HOME/.config/opencode"

  # Without its own global instructions file, OpenCode falls back to Claude
  # Code's ~/.claude/CLAUDE.md and exposes Claude-only imports to its model. A
  # marker-only wrapper prevents that fallback when no soul is active. Adopt an
  # absent or empty regular file, but preserve unrelated files and symlinks.
  if [ "$SOUL_ACTION" = none ] && [ "$SOUL_REQUESTED_DISCONNECT" = false ]; then
    OPENCODE_WRAPPER_PATH="$OPENCODE_HOME/AGENTS.md"
    if is_project_opencode_wrapper || is_project_soul_link "$OPENCODE_WRAPPER_PATH"; then
      :
    elif is_adoptable_instructions_path "$OPENCODE_WRAPPER_PATH"; then
      write_opencode_wrapper "$OPENCODE_WRAPPER_PATH"
    else
      echo "  Preserving existing OpenCode instructions: $OPENCODE_WRAPPER_PATH"
    fi
  fi

  # OpenCode's AGENTS.md has no import syntax, but opencode.json lists extra
  # instruction files, so the baseline and authority policy go there and stay
  # live. The soul above is independent of them.
  OPENCODE_CONFIG_PATH="$OPENCODE_HOME/opencode.json"
  if ! command -v python3 &>/dev/null ||
    ! python3 "$PROJECT_ROOT/opencode/install-instructions.py" \
      "$OPENCODE_CONFIG_PATH" "$BASELINE_POLICY" "$AUTHORITY_POLICY"; then
    echo "  Add these paths to \"instructions\" in $OPENCODE_CONFIG_PATH: $BASELINE_POLICY $AUTHORITY_POLICY"
  fi

  # OpenCode reads the shared skills folder, linked above.
  unlink_skills_from "$OPENCODE_HOME/skills"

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
        denied_permissions=$(denied_native_tools "$agent_file" "$OPENCODE_PERMISSION_MAP")

        {
          echo "---"
          echo "description: \"$escaped_agent_desc\""
          echo "$GENERATED_FILE_MARKER agents/$agent_basename.md"
          echo "mode: subagent"
          if [ -n "$denied_permissions" ]; then
            echo "permission:"
            printf '  %s: deny\n' $denied_permissions
          fi
          echo "---"
          printf '%s\n' "$agent_prompt"
        } | write_generated_file "$OPENCODE_HOME/agents/$agent_basename.md"
        LINKED_ANY=true
      fi
    done
    prune_retired_generated_files "$OPENCODE_HOME/agents" agents .md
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
        cmd_prompt=$(extract_command_prompt "$cmd_file" | convert_command_placeholders)

        write_generated_file "$OPENCODE_HOME/commands/$cmd_basename.md" <<EOF
---
description: "$escaped_cmd_desc"
$GENERATED_FILE_MARKER commands/$cmd_basename.toml
---
$cmd_prompt
EOF
        LINKED_ANY=true
      fi
    done
  fi
  prune_retired_generated_files "$OPENCODE_HOME/commands" commands .md
fi

# 5.5 Pi coding agent, standalone and inside Pi Poly Agent
# Configure one Pi agent folder. Pi reads skills from the shared folder, linked
# above, whatever its agent folder is. Setup replaces a prompt only if it
# carries setup's marker. Earlier setups wrote Pi's prompts without one, so with
# adopt_unmarked=true an unmarked prompt of the same name is setup's too.
configure_pi_agent_home() {
  local label="$1" agent_home="$2" adopt_unmarked="$3"
  local cmd_file cmd_basename cmd_desc escaped_cmd_desc cmd_prompt prompt_file

  echo "Configuring $label..."
  make_agent_home "$agent_home"
  if [ "$SOUL_ACTION" = none ] && [ "$SOUL_REQUESTED_DISCONNECT" = false ]; then
    refresh_copy_wrapper "$label" "$agent_home/AGENTS.md" "$PI_WRAPPER_MARKER"
  fi

  mkdir -p "$agent_home/prompts"
  unlink_skills_from "$agent_home/skills"

  # Pi templates do not execute Gemini's !{command} substitutions, so the
  # prompt asks the model to run those commands, and keeps Pi's argument
  # placeholder.
  for cmd_file in "$COMMANDS_DIR"/*.toml; do
    [ -f "$cmd_file" ] || continue
    cmd_basename=$(basename "$cmd_file" .toml)
    prompt_file="$agent_home/prompts/$cmd_basename.md"
    if [ "$adopt_unmarked" = false ] && [ -f "$prompt_file" ] && [ ! -L "$prompt_file" ] &&
      [ -z "$(generated_file_source "$prompt_file")" ]; then
      echo "    preserved existing $prompt_file"
      continue
    fi
    cmd_desc=$(extract_toml_string "$cmd_file" description)
    escaped_cmd_desc=$(printf '%s' "${cmd_desc:-Custom command}" | escape_yaml_double_quoted)
    # The single-quoted $ARGUMENTS is literal output.
    # shellcheck disable=SC2016
    cmd_prompt=$(command_prompt_for_model "$cmd_file" | sed 's/{{args}}/$ARGUMENTS/g')
    {
      printf '%s\n' '---' "description: \"$escaped_cmd_desc\"" \
        "$GENERATED_FILE_MARKER commands/$cmd_basename.toml" '---'
      printf '%s\n' "$cmd_prompt"
    } | write_generated_file "$prompt_file"
    LINKED_ANY=true
  done
  prune_retired_generated_files "$agent_home/prompts" commands .md
  echo "  Skipping agents: Pi core has no subagent loader."
}

if cli_enabled pi && client_present pi; then
  # Poly's launcher sets PI_CODING_AGENT_DIR to its profile. Pi's folder is
  # then the Poly profile, which gets Poly's rule whether or not this run
  # selects Poly.
  pi_adopts_unmarked=true
  if same_folder "$PI_AGENT_HOME" "$POLY_PROFILE"; then
    pi_adopts_unmarked=false
  fi
  configure_pi_agent_home Pi "$PI_AGENT_HOME" "$pi_adopts_unmarked"
fi
if cli_enabled poly && poly_profile_writable; then
  configure_pi_agent_home Poly "$POLY_PROFILE" false
fi

# Register stdio commands without starting servers or indexing this checkout.
# MemPalace activation also includes its supported hooks and transcript backfill.
configure_optional_mcp() {
  local selected_cli="$1"
  # Poly's Pi reads mcp.json from the Poly profile, so the Pi installers write
  # there. Poly loads no native resources until the user trusts them.
  if [ "$selected_cli" = poly ]; then
    poly_profile_writable || return 0
    make_poly_profile
    echo "  Poly profile $POLY_PROFILE:"
    PI_CODING_AGENT_DIR="$POLY_PROFILE" configure_optional_mcp pi
    # Without the variable, Poly opens the default profile, not this one.
    local poly_env=""
    if [ -n "${PI_POLY_PROFILE:-}" ]; then
      poly_env="PI_POLY_PROFILE=$(printf '%q' "$POLY_PROFILE") "
    fi
    if command -v poly &>/dev/null; then
      echo "  Poly: review $POLY_PROFILE/mcp.json, then run '${poly_env}poly launch --trust-native-resources' once."
    elif [ -n "$poly_env" ]; then
      # Poly run from a checkout has no poly command.
      echo "  Poly: review $POLY_PROFILE/mcp.json, then start Poly once with ${poly_env}and --trust-native-resources."
    else
      echo "  Poly: review $POLY_PROFILE/mcp.json, then start Poly once with --trust-native-resources."
    fi
    return 0
  fi
  if [ "$WITH_SERENA" = true ]; then
    if [ "$INSTALL_SERENA" = true ]; then
      python3 "$PROJECT_ROOT/mcp/install-serena.py" --installed "$selected_cli" "$SERENA_SERVER"
    else
      python3 "$PROJECT_ROOT/mcp/install-serena.py" "$selected_cli" "$(command -v uvx)"
    fi
  fi
  if [ "$WITH_CODEBASE_MEMORY" = true ]; then
    python3 "$PROJECT_ROOT/mcp/install-codebase-memory.py" "$selected_cli" "$CODEBASE_MEMORY_SERVER"
  fi
  if [ "$WITH_MEMPALACE" = true ]; then
    python3 "$PROJECT_ROOT/mcp/install-mempalace.py" "$selected_cli" "$MEMPALACE_SERVER"
    python3 "$PROJECT_ROOT/mcp/mempalace_capture.py" setup "$selected_cli" "$MEMPALACE_CLI"
  fi
}

if [ "$WITH_SERENA" = true ] || [ "$WITH_CODEBASE_MEMORY" = true ] || [ "$WITH_MEMPALACE" = true ]; then
  for_selected_client configure_optional_mcp
fi
if [ "$WITH_SERENA" = true ] || [ "$WITH_CODEBASE_MEMORY" = true ]; then
  echo "Code intelligence setup complete. Restart the selected clients to load MCP servers."
fi
if [ "$WITH_MEMPALACE" = true ]; then
  echo "MemPalace setup complete. Restart the selected clients to load MCP and auto-save hooks."
fi

register_tokeneconomizer_client() {
  python3 "$PROJECT_ROOT/plugins/install-tokeneconomizer.py" --register "$1"
}

if [ "$WITH_TOKENECONOMIZER" = true ]; then
  for_selected_client register_tokeneconomizer_client
fi

# --- 6. Prune Stale Links ---
# Runs after linking, so anything still pointing into this repository without a
# matching source is genuinely stale rather than not-yet-created.
#
# Generated agent and command files carry a marker naming their source, and
# each CLI's install step prunes the marked files whose source is gone. Here
# setup removes older, unmarked files: the agents listed in RETIRED_AGENTS and
# unchanged manifest copies in ~/.gemini/agents. Setup no longer configures
# Gemini CLI, so it leaves ~/.gemini/skills and ~/.gemini/commands alone.
if [ "$LINKED_ANY" = true ]; then
  echo "Pruning stale links from previous runs..."

  # Use the same selection and availability checks as installation.
  if cli_enabled claude && command -v claude &>/dev/null; then
    prune_project_links "$HOME/.claude/skills"
    prune_retired_agents "$HOME/.claude/agents" .md
  fi
  if uses_shared_skills; then
    prune_project_links "$SHARED_SKILLS_DIR"
  fi
  if cli_enabled codex && command -v codex &>/dev/null; then
    prune_retired_agents "$HOME/.codex/agents" .toml
  fi
  if cli_enabled opencode && command -v opencode &>/dev/null; then
    prune_retired_agents "$HOME/.config/opencode/agents" .md
  fi
  if cli_enabled antigravity && command -v agy &>/dev/null; then
    # Earlier Gemini CLI runs left agents in ~/.gemini/agents, which
    # Antigravity also reads.
    prune_retired_agents "$HOME/.gemini/agents" .md
    prune_agent_copies "$HOME/.gemini/agents"
    # An agy before 1.5.16 still has links here.
    prune_project_links "$HOME/.gemini/antigravity-cli/skills"
    # Runs before the stale-link loop below, so that loop can then remove
    # the emptied agent directory.
    prune_retired_agents "$HOME/.gemini/antigravity/agents" /agent.json
    prune_retired_agents "$HOME/.gemini/config/agents" .md
  fi

  # Earlier runs wrote each Antigravity agent as agents/<name>/agent.json plus
  # an instructions link into agents/, a layout Antigravity no longer reads.
  # Those links are ours. An agent.json is ours when it matches what setup
  # wrote for the current manifest, or prune_retired_agents above proved it
  # ours. Keep anything else for manual cleanup.
  AGY_PRUNE_HOME="$HOME/.gemini/antigravity/agents"
  if cli_enabled antigravity && command -v agy &>/dev/null && [ -d "$AGY_PRUNE_HOME" ]; then
    for agent_dir in "$AGY_PRUNE_HOME"/*; do
      [ -d "$agent_dir" ] || continue
      [ ! -L "$agent_dir" ] || continue
      agent_basename="$(basename "$agent_dir")"
      agent_link="$agent_dir/$agent_basename.md"
      [ -L "$agent_link" ] || continue

      agent_link_target="$(readlink "$agent_link")"
      case "$agent_link_target" in
      "$AGENTS_DIR"/*) ;;
      *) continue ;;
      esac

      rm -f "$agent_link"
      echo "    pruned (legacy agent link): $agent_link"
      agent_manifest="$AGENTS_DIR/$agent_basename.md"
      if [ -f "$agent_dir/agent.json" ] && [ -f "$agent_manifest" ] &&
        legacy_antigravity_agent_json "$agent_manifest" | cmp -s - "$agent_dir/agent.json"; then
        rm -f "$agent_dir/agent.json"
      fi
      if ! rmdir "$agent_dir" 2>/dev/null; then
        echo "    Preserved remaining agent files for manual cleanup: $agent_dir"
      fi
    done
  fi

  echo "  Prune complete."
fi

# Section 1 already stopped every other run without a selected CLI. A
# disconnect gets here after removing what it owns, and still reports it.
if [ "$LINKED_ANY" = false ]; then
  report_no_selected_cli
  exit 1
fi

SETUP_WARNINGS=()
[ "$SKIPPED_SKILLS" -eq 0 ] || SETUP_WARNINGS+=("$SKIPPED_SKILLS skill links skipped")
[ "$PRESERVED_INSTRUCTIONS" -eq 0 ] || SETUP_WARNINGS+=("$PRESERVED_INSTRUCTIONS instruction files not replaced")
if [ "${#SETUP_WARNINGS[@]}" -gt 0 ]; then
  SETUP_WARNING_SUMMARY="$(printf '%s, ' "${SETUP_WARNINGS[@]}")"
  echo "Setup complete with warnings: ${SETUP_WARNING_SUMMARY%, } because existing paths were preserved." >&2
else
  echo "Setup complete!"
fi
