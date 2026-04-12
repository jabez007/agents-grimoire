#!/usr/bin/env bash
# Git subtree management script
# FORMAT (per line in subtrees.cfg):
#   remote_name repo_url ref local_prefix [flags...]
# Supported flags:
#   skip_update   -> Do not pull updates if directory already exists.
# Usage:
#   subtrees.sh                # process all entries
#   subtrees.sh remoteA remoteB  # process only specified remotes
#   subtrees.sh -n              # dry-run all
#   subtrees.sh -n remoteA      # dry-run selected
set -euo pipefail
IFS=$'\n\t'

# This handles different shells (sh, bash, zsh) and symlinks
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
CONFIG_FILE="$SCRIPT_DIR/subtrees.cfg"

# Parse arguments (dry-run + selective remotes)
DRY_RUN=0
REQUESTED_REMOTES=()
for arg in "$@"; do
  case "$arg" in
  -n | --dry-run) DRY_RUN=1 ;;
  *) REQUESTED_REMOTES+=("$arg") ;;
  esac
done

echo "Starting Git Subtree Setup and Update..."
echo "Reading configuration from: $CONFIG_FILE"

# Check inside git repo
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
  echo "Error: Not inside a git repository."
  exit 1
}

# Require clean working tree unless dry-run
if [ "$DRY_RUN" -eq 0 ]; then
  if ! git diff --quiet || ! git diff --cached --quiet; then
    echo "Error: Uncommitted changes present. Please commit or stash before running."
    exit 1
  fi
else
  echo "DRY-RUN mode enabled. No changes will be made."
fi

# Check if the configuration file exists
if [ ! -f "$CONFIG_FILE" ]; then
  echo "Error: Configuration file '$CONFIG_FILE' not found."
  exit 1
fi

# Helper to run git (respects dry-run)
run_git() {
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "DRY-RUN: git $*"
  else
    git "$@"
  fi
}

# Process each line
while read -r line; do
  # Skip empty or comment lines
  if [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]]; then
    continue
  fi

  # Tokenize line (Temporarily set IFS to default for tokenization)
  IFS=$' \t\n' read -r -a parts <<<"$line"
  if [ "${#parts[@]}" -lt 4 ]; then
    echo "Skipping malformed line (needs >=4 fields): $line"
    continue
  fi

  remote_name="${parts[0]}"
  repo_url="${parts[1]}"
  branch_name="${parts[2]}"
  local_prefix="${parts[3]}"
  flags=("${parts[@]:4}")

  # Selective processing
  if [ "${#REQUESTED_REMOTES[@]}" -gt 0 ]; then
    found=0
    for r in "${REQUESTED_REMOTES[@]}"; do
      if [ "$r" = "$remote_name" ]; then
        found=1
        break
      fi
    done
    if [ $found -eq 0 ]; then
      continue
    fi
  fi

  # Flag handling (extended: src=<subdir> to vendor only that subdirectory)
  SKIP_UPDATE=0
  SOURCE_SUBDIR=""
  for f in "${flags[@]}"; do
    case "$f" in
    skip_update) SKIP_UPDATE=1 ;;
    src=*) SOURCE_SUBDIR="${f#src=}" ;;
    esac
  done

  # Validate SOURCE_SUBDIR if specified
  if [ -n "$SOURCE_SUBDIR" ]; then
    # Reject path traversal attempts
    if [[ "$SOURCE_SUBDIR" == *..* ]]; then
      echo "Error: SOURCE_SUBDIR contains '..' which is not allowed: $SOURCE_SUBDIR"
      exit 1
    fi
    # Reject leading dash (could be interpreted as flag)
    if [[ "$SOURCE_SUBDIR" == -* ]]; then
      echo "Error: SOURCE_SUBDIR cannot start with '-': $SOURCE_SUBDIR"
      exit 1
    fi
    # Reject absolute paths
    if [[ "$SOURCE_SUBDIR" == /* ]]; then
      echo "Error: SOURCE_SUBDIR must be a relative path: $SOURCE_SUBDIR"
      exit 1
    fi
  fi

  echo ""
  echo "--- Processing: $local_prefix (remote: $remote_name, ref: $branch_name) ---"

  # Validate remote ref exists (network check)
  if ! git ls-remote --exit-code "$repo_url" "$branch_name" &>/dev/null; then
    echo "Error: Ref '$branch_name' not found at '$repo_url'. Skipping."
    continue
  fi

  # Add / update remote
  if git remote get-url "$remote_name" >/dev/null 2>&1; then
    current_url="$(git remote get-url "$remote_name")"
    if [ "$current_url" != "$repo_url" ]; then
      echo "Updating remote '$remote_name' URL."
      run_git remote set-url "$remote_name" "$repo_url"
    else
      echo "Remote '$remote_name' already configured."
    fi
  else
    echo "Adding remote: $remote_name ($repo_url)"
    run_git remote add "$remote_name" "$repo_url"
  fi

  # Determine effective remote/ref (support src= subdirectory extraction via temporary worktree)
  effective_remote="$remote_name"
  effective_ref="$branch_name"
  if [ -n "$SOURCE_SUBDIR" ]; then
    echo "Preparing split (temporary worktree) of subdirectory '$SOURCE_SUBDIR' from $remote_name/$branch_name..."
    run_git fetch "$remote_name" "$branch_name"
    # Pre-validate the subdirectory exists in the remote branch tip
    if ! git show "$remote_name/$branch_name:$SOURCE_SUBDIR" &>/dev/null; then
      echo "Error: subdirectory '$SOURCE_SUBDIR' not found in $remote_name/$branch_name. Skipping."
      continue
    fi
    # Sanitize branch name by replacing invalid characters with underscores
    sanitized_remote=$(echo "$remote_name" | tr -c '[:alnum:]_-' '_')
    sanitized_prefix=$(echo "$local_prefix" | tr -c '[:alnum:]_-' '_' | tr '/' '_')
    split_branch="__split_${sanitized_remote}_${sanitized_prefix}"
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "DRY-RUN: tmp_wt=\$(mktemp -d "${TMPDIR:-/tmp}/subtree_${sanitized_remote}_${sanitized_prefix}_XXXXXX")"
      echo "DRY-RUN: git worktree add --detach \"\$tmp_wt\" \"$remote_name/$branch_name\""
      if git show-ref --verify --quiet "refs/heads/$split_branch"; then
        echo "DRY-RUN: git branch -D \"$split_branch\"  # delete existing split branch"
      else
        echo "DRY-RUN: (split branch '$split_branch' does not exist; nothing to delete)"
      fi
      echo "DRY-RUN: (in \$tmp_wt) git subtree split --prefix=\"$SOURCE_SUBDIR\" -b \"$split_branch\""
      echo "DRY-RUN: git worktree remove --force \"\$tmp_wt\""
      echo "DRY-RUN: git worktree prune"
    else
      tmp_wt="$(mktemp -d "${TMPDIR:-/tmp}/subtree_${sanitized_remote}_${sanitized_prefix}_XXXXXX")"
      cleanup() {
        if [ -d "$tmp_wt" ]; then
          git worktree remove --force "$tmp_wt" 2>/dev/null || rm -rf "$tmp_wt" || true
          git worktree prune 2>/dev/null || true
        fi
      }
      trap cleanup EXIT

      if ! git worktree add --detach "$tmp_wt" "$remote_name/$branch_name"; then
        echo "Error: failed to create worktree at $tmp_wt. Skipping."
        cleanup
        trap - EXIT
        continue
      fi

      (
        cd "$tmp_wt"
        # Delete existing split branch if present to avoid subtree split -b failure
        if git show-ref --verify --quiet "refs/heads/$split_branch"; then
          git branch -D "$split_branch"
        fi
        if ! git subtree split --prefix="$SOURCE_SUBDIR" -b "$split_branch"; then
          echo "Error: git subtree split failed for prefix '$SOURCE_SUBDIR'."
          exit 2
        fi
      ) || {
        echo "Error: subtree split subshell failed. Skipping."
        cleanup
        trap - EXIT
        continue
      }

      git worktree remove --force "$tmp_wt" || rm -rf "$tmp_wt" || true
      git worktree prune || true
      trap - EXIT
    fi

    effective_remote="."
    effective_ref="$split_branch"
  fi

  # Add or update subtree
  if [ -d "$local_prefix" ] && [ "$(ls -A "$local_prefix" 2>/dev/null | wc -l)" -gt 0 ]; then
    echo "Directory '$local_prefix' exists."
    if [ $SKIP_UPDATE -eq 1 ]; then
      echo "Skipping update due to 'skip_update' flag."
      continue
    fi
    echo "Fetching and pulling subtree updates..."
    if run_git fetch "$remote_name" "$branch_name"; then
      if run_git subtree pull --prefix="$local_prefix" "$effective_remote" "$effective_ref" --squash; then
        echo "Subtree update successful."
      else
        echo "Subtree pull failed for $local_prefix. Attempting re-initialization via 'subtree add'..."
        if run_git subtree add --prefix="$local_prefix" "$effective_remote" "$effective_ref" --squash; then
          echo "Re-initialization succeeded. You may re-run the script for future updates."
        else
          echo "ERROR: Re-initialization (subtree add) failed for $local_prefix. Manual intervention required."
          exit 1
        fi
      fi
    else
      echo "Error: Fetch from '$remote_name' failed."
      exit 1
    fi
  else
    echo "Adding subtree for $local_prefix from ref $effective_ref..."
    # Fetch if we are not splitting (split path already fetched above)
    if [ -z "$SOURCE_SUBDIR" ]; then
      run_git fetch "$remote_name" "$branch_name"
    fi
    if run_git subtree add --prefix="$local_prefix" "$effective_remote" "$effective_ref" --squash; then
      echo "Subtree added successfully."
    else
      echo "Error adding subtree for $local_prefix. Exiting."
      exit 1
    fi
  fi

done <"$CONFIG_FILE"

echo ""
if [ "$DRY_RUN" -eq 1 ]; then
  echo "DRY-RUN complete. No changes made."
else
  echo "Git Subtree Setup and Update Complete!"
  echo "Remember to 'git push' if new commits were created."
fi
