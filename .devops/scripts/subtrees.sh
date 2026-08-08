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
#   subtrees.sh --no-prune      # keep the split branches and remotes afterwards
#
# After processing, the script removes the scratch refs it created (__split_*
# branches and config-named remotes) and runs gc. 'origin' is never touched.
set -euo pipefail
IFS=$'\n\t'

# This handles different shells (sh, bash, zsh) and symlinks
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
CONFIG_FILE="$SCRIPT_DIR/subtrees.cfg"

# Parse arguments (dry-run + prune toggle + selective remotes)
DRY_RUN=0
PRUNE=1
REQUESTED_REMOTES=()
for arg in "$@"; do
  case "$arg" in
  -n | --dry-run) DRY_RUN=1 ;;
  --no-prune) PRUNE=0 ;;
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

# Entries that failed validation. Collected rather than aborted on, so one bad
# config line cannot block the remaining entries from updating. Reported as a
# summary at the end, where a non-empty list forces a non-zero exit.
FAILED_ENTRIES=()

# Resolve the tree-ish used to inspect a remote's contents.
# The main loop only fetches for real outside dry-run, so in dry-run the
# remote-tracking ref does not exist and every src= path would look missing.
# Fetching by URL into FETCH_HEAD reads the real remote in both modes without
# adding a remote or touching the working tree.
resolve_remote_treeish() {
  local remote_name="$1" repo_url="$2" branch_name="$3"

  if [ "$DRY_RUN" -eq 0 ]; then
    printf '%s/%s' "$remote_name" "$branch_name"
    return 0
  fi

  # Validation only reads the tree object at SOURCE_SUBDIR, so a shallow fetch
  # is enough; a full fetch pulls entire upstream histories and can add >100 MB
  # to .git per run.
  #
  # Deliberately NOT --filter=blob:none: a filtered fetch registers the URL as a
  # promisor remote and turns this into a partial clone, after which git tries
  # to lazily fetch missing blobs and real subtree operations fail outright.
  git fetch --quiet --depth 1 "$repo_url" "$branch_name" >/dev/null 2>&1 || return 1
  printf 'FETCH_HEAD'
}

# Remove the scratch refs this script creates.
#
# Each entry adds a remote and, for src= entries, a __split_* branch. Neither is
# needed once the subtree merge lands: the vendored content lives in this repo's
# own squash commits, and a later run re-adds and re-fetches whatever it needs.
# Left alone they accumulate, and the fetched upstream histories they anchor can
# grow .git to a hundred times the size of the working tree.
#
# Only refs this script is responsible for are touched: __split_* branches, and
# remotes named in the config. 'origin' and any hand-added remote are never
# removed.
prune_scratch_refs() {
  local pruned=0 branch remote configured_remotes=()

  mapfile -t configured_remotes < <(awk '!/^[[:space:]]*#/ && NF >= 4 {print $1}' "$CONFIG_FILE")

  while IFS= read -r branch; do
    [ -n "$branch" ] || continue
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "DRY-RUN: git branch -D $branch"
    else
      git branch -D "$branch" >/dev/null 2>&1 && echo "  removed split branch: $branch"
    fi
    pruned=$((pruned + 1))
  done < <(git for-each-ref --format='%(refname:short)' 'refs/heads/__split_*')

  for remote in "${configured_remotes[@]:-}"; do
    [ -n "$remote" ] && [ "$remote" != "origin" ] || continue
    git remote get-url "$remote" >/dev/null 2>&1 || continue
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "DRY-RUN: git remote remove $remote"
    else
      git remote remove "$remote" && echo "  removed remote: $remote"
    fi
    pruned=$((pruned + 1))
  done

  [ "$pruned" -eq 0 ] && echo "  No scratch refs to prune."

  # Dropping those refs only makes the fetched objects unreachable; gc is what
  # actually reclaims the disk they were holding. Dry-run has nothing to unlink
  # but still leaves objects behind from its validation fetches, so it collects
  # too -- gc rewrites no refs and changes no content, so this keeps the
  # "no changes" promise while stopping .git from growing on every preview.
  if [ "$pruned" -eq 0 ] && [ "$DRY_RUN" -eq 0 ]; then
    return 0
  fi

  echo "  Reclaiming unreachable objects (git gc)..."
  git gc --prune=now --quiet || echo "  Warning: git gc failed; disk will be reclaimed on the next gc."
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

  # Validate remote ref exists (network check).
  # A missing ref is a config error, not a transient condition, so it is
  # recorded and fails the run rather than being skipped silently.
  # ls-remote --exit-code distinguishes the two causes the old message
  # conflated: 2 means the repo was reachable but has no such ref, anything
  # else (typically 128) means the repo itself could not be read.
  # Captured via '||' rather than 'if ! ...' because inside an 'if !' branch
  # $? is the status of the negation (always 0), not of ls-remote.
  ls_remote_status=0
  git ls-remote --exit-code "$repo_url" "$branch_name" &>/dev/null || ls_remote_status=$?
  if [ "$ls_remote_status" -ne 0 ]; then
    if [ "$ls_remote_status" -eq 2 ]; then
      echo "ERROR [$remote_name]: ref '$branch_name' does not exist at '$repo_url'." >&2
      echo "       The branch was likely renamed or deleted upstream. Update the ref in subtrees.cfg." >&2
      FAILED_ENTRIES+=("$remote_name: ref '$branch_name' not found upstream (renamed or deleted?)")
    else
      echo "ERROR [$remote_name]: could not read '$repo_url' (git ls-remote exit $ls_remote_status)." >&2
      echo "       Check the URL, your network, and your credentials for private repos." >&2
      FAILED_ENTRIES+=("$remote_name: repository unreachable at '$repo_url'")
    fi
    continue
  fi

  # Add / check remote
  if git remote get-url "$remote_name" >/dev/null 2>&1; then
    current_url="$(git remote get-url "$remote_name")"
    if [ "$current_url" != "$repo_url" ]; then
      echo "Error: Remote '$remote_name' already exists with a different URL: $current_url"
      echo "Configured URL: $repo_url"
      exit 1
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
    # Pre-validate the subdirectory exists and is a tree object.
    # A src= path that has vanished upstream (renamed or removed) is a config
    # error, not a transient condition: report it loudly and fail the run.
    if ! treeish="$(resolve_remote_treeish "$remote_name" "$repo_url" "$branch_name")"; then
      echo "ERROR [$remote_name]: could not fetch '$branch_name' from '$repo_url' to validate src='$SOURCE_SUBDIR'." >&2
      FAILED_ENTRIES+=("$remote_name: fetch failed while validating src='$SOURCE_SUBDIR'")
      continue
    fi

    object_type=$(git cat-file -t "$treeish:$SOURCE_SUBDIR" 2>/dev/null || echo "none")
    if [ "$object_type" != "tree" ]; then
      if [ "$object_type" == "blob" ]; then
        echo "ERROR [$remote_name]: src='$SOURCE_SUBDIR' is a file in $remote_name/$branch_name, but subtree split requires a directory." >&2
        FAILED_ENTRIES+=("$remote_name: src='$SOURCE_SUBDIR' is a file, not a directory")
      else
        echo "ERROR [$remote_name]: src='$SOURCE_SUBDIR' does not exist in $remote_name/$branch_name." >&2
        echo "       The path was likely renamed or removed upstream. Update '$local_prefix' in subtrees.cfg." >&2
        FAILED_ENTRIES+=("$remote_name: src='$SOURCE_SUBDIR' not found upstream (renamed or removed?)")
      fi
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
        echo "Error: Subtree pull failed for $local_prefix. Manual intervention required (the repo may be in a merge conflict state)."
        exit 1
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

if [ "$PRUNE" -eq 1 ]; then
  echo ""
  echo "--- Pruning scratch refs created by this script ---"
  prune_scratch_refs
fi

echo ""
if [ "${#FAILED_ENTRIES[@]}" -gt 0 ]; then
  echo "=====================================================================" >&2
  echo "FAILED: ${#FAILED_ENTRIES[@]} entr$([ "${#FAILED_ENTRIES[@]}" -eq 1 ] && echo y || echo ies) could not be processed:" >&2
  for failure in "${FAILED_ENTRIES[@]}"; do
    echo "  - $failure" >&2
  done
  echo "=====================================================================" >&2
  echo "Fix the offending entries in $CONFIG_FILE and re-run." >&2
  if [ "$DRY_RUN" -eq 0 ]; then
    echo "Any other entries in this run were processed normally." >&2
  fi
  exit 1
fi

if [ "$DRY_RUN" -eq 1 ]; then
  echo "DRY-RUN complete. No changes made."
else
  echo "Git Subtree Setup and Update Complete!"
  echo "Remember to 'git push' if new commits were created."
fi
