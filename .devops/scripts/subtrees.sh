#!/usr/bin/env bash
# Git subtree management script
# FORMAT (per line in subtrees.cfg):
#   remote_name repo_url ref local_prefix [flags...]
# Supported flags:
#   skip_update    -> Do not pull updates if directory already exists.
#   src=<subdir>   -> Vendor only that subdirectory of the upstream ref.
# Usage:
#   subtrees.sh                  # process all entries
#   subtrees.sh remoteA remoteB  # process only specified remotes
#   subtrees.sh -n               # dry-run all
#   subtrees.sh -n remoteA       # dry-run selected
#   subtrees.sh --no-prune       # keep the split branches and remotes afterwards
#   subtrees.sh --no-gc          # prune the scratch refs but skip 'git gc'
#   subtrees.sh -h               # print this text
#
# After processing, the script removes the scratch refs it created (__split_*
# branches and config-named remotes) and runs gc. 'origin' is never touched.
# When remotes are named on the command line, only those entries' scratch refs
# are pruned.
#
# NOTE ON GC: the reclaim step is 'git gc --prune=now', which discards every
# unreachable object in the repository -- not just the upstream histories this
# script fetched. Dropped stashes and commits from an aborted rebase go with
# them. That is deliberate: the vendored fetches can add >100 MB per run and a
# grace period would leave it on disk. Pass --no-gc to keep the objects.
set -euo pipefail
IFS=$'\n\t'

# This handles different shells (sh, bash, zsh) and symlinks
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
CONFIG_FILE="$SCRIPT_DIR/subtrees.cfg"

# Print the usage block from the header comment above, so there is one copy of
# it to keep current. Everything from the FORMAT line to the last comment line
# before 'set -e', with the leading '# ' stripped.
usage() {
  sed -n '3,/^set -euo/{/^set -euo/!s/^#[[:space:]]\{0,1\}//p;}' "${BASH_SOURCE[0]}"
}

# Parse arguments (help + dry-run + prune/gc toggles + selective remotes)
DRY_RUN=0
PRUNE=1
RUN_GC=1
REQUESTED_REMOTES=()
for arg in "$@"; do
  case "$arg" in
  -h | --help)
    usage
    exit 0
    ;;
  -n | --dry-run) DRY_RUN=1 ;;
  --no-prune) PRUNE=0 ;;
  --no-gc) RUN_GC=0 ;;
  # A remote name never starts with '-', so a dash-prefixed argument is a
  # mistyped flag. Left to the catch-all below it would select no entries, do
  # nothing, and still exit 0 -- a typo must not look like a successful run.
  -*)
    echo "Error: unknown option '$arg'." >&2
    echo "       Valid options: -h/--help, -n/--dry-run, --no-prune, --no-gc" >&2
    exit 1
    ;;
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

# 'git subtree' ships in contrib and is packaged separately on several distros,
# so check up front rather than failing partway through with entries fetched.
# A missing subcommand exits 1, a present one exits 129 after printing usage, so
# match the usage text rather than the status. Captured into a variable, not
# piped into grep, because 'pipefail' would surface that 129 as a failure.
SUBTREE_HELP="$(git subtree -h 2>&1 || true)"
case "$SUBTREE_HELP" in
*"usage: git subtree"*) ;;
*)
  echo "Error: 'git subtree' is not available in this git installation." >&2
  echo "       Debian/Ubuntu: apt install git-subtree | macOS: it ships with git" >&2
  exit 1
  ;;
esac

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

# A named remote that is not in the config selects nothing: no vendoring, and no
# cleanup either since pruning is scoped to the selection. Caught here, before
# any network work, so a misspelling cannot pass for a successful run.
# IFS is set per-read because the global IFS excludes the space.
if [ "${#REQUESTED_REMOTES[@]}" -gt 0 ]; then
  KNOWN_REMOTES=()
  while IFS=$' \t' read -r cfg_remote _ _ cfg_prefix _ <&5; do
    case "$cfg_remote" in '' | \#*) continue ;; esac
    [ -n "$cfg_prefix" ] || continue
    KNOWN_REMOTES+=("$cfg_remote")
  done 5<"$CONFIG_FILE"

  UNKNOWN_REMOTES=()
  for requested in "${REQUESTED_REMOTES[@]}"; do
    requested_found=0
    for cfg_remote in "${KNOWN_REMOTES[@]:-}"; do
      if [ "$cfg_remote" = "$requested" ]; then
        requested_found=1
        break
      fi
    done
    if [ "$requested_found" -eq 0 ]; then
      UNKNOWN_REMOTES+=("$requested")
    fi
  done

  if [ "${#UNKNOWN_REMOTES[@]}" -gt 0 ]; then
    # "${array[*]}" joins on the first character of IFS, a newline here. Set in
    # a subshell so the global IFS is left alone.
    echo "Error: no such remote in $CONFIG_FILE: $(IFS=' ' && printf '%s' "${UNKNOWN_REMOTES[*]}")" >&2
    echo "       Configured remotes: $(IFS=' ' && printf '%s' "${KNOWN_REMOTES[*]:-(none)}")" >&2
    exit 1
  fi
fi

# Helper to run git (respects dry-run)
run_git() {
  if [ "$DRY_RUN" -eq 1 ]; then
    # "$*" would join on the first character of IFS, a newline here, putting
    # every argument on its own line. Space-join explicitly.
    printf 'DRY-RUN: git'
    printf ' %s' "$@"
    printf '\n'
  else
    git "$@"
  fi
}

# Entries that failed validation. Collected rather than aborted on, so one bad
# config line cannot block the remaining entries from updating. Reported as a
# summary at the end, where a non-empty list forces a non-zero exit.
FAILED_ENTRIES=()

# Sanitize one path or remote name into a git ref component.
#
# printf, not echo: echo's trailing newline is outside the -c set, so tr would
# translate it too and leave a stray '_' on the end. The complement set already
# maps '/', so no second tr is needed.
sanitize_ref_component() {
  printf '%s' "$1" | tr -c '[:alnum:]_-' '_'
}

# Throwaway bare repositories used by the dry-run probe below, memoized by
# "<url> <ref>". The config vendors many subdirectories out of a handful of
# upstreams, so probing per entry re-downloads the same history several times
# over, at roughly 20s and 75MB apiece. The config is whitespace-delimited, so
# a space is an unambiguous key separator.
#
# Parallel indexed arrays rather than an associative one: macOS still ships bash
# 3.2, and nothing in this script uses a bash 4 construct.
#
# A key can also hold PROBE_UNREACHABLE, so a fetch that already failed is
# reported once rather than retried per entry.
PROBE_UNREACHABLE='!unreachable'
PROBE_KEYS=()
PROBE_DIRS=()

# Cached probe directory for a key, or empty when not yet probed.
probe_lookup() {
  local key="$1" i

  [ "${#PROBE_KEYS[@]}" -gt 0 ] || return 0

  for i in "${!PROBE_KEYS[@]}"; do
    if [ "${PROBE_KEYS[$i]}" = "$key" ]; then
      printf '%s' "${PROBE_DIRS[$i]}"
      return 0
    fi
  done

  return 0
}

# Drop every probe directory. On EXIT so an interrupt part way through a dry-run
# does not strand them in TMPDIR. Only dry-run creates probes, and the split path
# installs its own EXIT trap only outside dry-run, so the two never contend.
cleanup_probe_dirs() {
  local dir

  [ "${#PROBE_DIRS[@]}" -gt 0 ] || return 0

  for dir in "${PROBE_DIRS[@]}"; do
    if [ "$dir" != "$PROBE_UNREACHABLE" ]; then
      rm -rf "$dir"
    fi
  done

  PROBE_KEYS=()
  PROBE_DIRS=()
}

if [ "$DRY_RUN" -eq 1 ]; then
  trap cleanup_probe_dirs EXIT
fi

# Report the object type at <subdir> of a remote's <branch>, as one of
# 'tree', 'blob', 'none' (path absent) or 'unreachable' (remote unreadable).
#
# Assigns to REMOTE_SUBDIR_TYPE rather than printing: a command substitution
# would run this in a subshell, where the probe cache cannot persist and every
# probe directory would leak.
#
# Outside dry-run the main loop has already fetched, so the remote-tracking ref
# answers directly. In dry-run nothing has been fetched, and the three obvious
# ways to read the remote all damage this repository:
#
#   - a plain fetch pulls entire upstream histories, >100 MB per run
#   - 'fetch --depth 1' marks this repo SHALLOW, undone only by the gc at the
#     very end, which --no-prune, --no-gc, a mid-loop 'exit 1' and Ctrl-C skip
#   - --filter=blob:none registers the URL as a promisor remote and turns this
#     into a partial clone, after which real subtree operations fail outright
#
# So the probe fetches into a throwaway bare repo. Nothing enters this
# repository's object store, which is what makes dry-run genuinely read-only.
REMOTE_SUBDIR_TYPE=""
remote_subdir_object_type() {
  local remote_name="$1" repo_url="$2" branch_name="$3" subdir="$4"
  local key probe_dir

  if [ "$DRY_RUN" -eq 0 ]; then
    REMOTE_SUBDIR_TYPE="$(git cat-file -t "$remote_name/$branch_name:$subdir" 2>/dev/null || printf 'none')"
    return 0
  fi

  key="$repo_url $branch_name"
  probe_dir="$(probe_lookup "$key")"

  if [ -z "$probe_dir" ]; then
    probe_dir="$(mktemp -d "${TMPDIR:-/tmp}/subtree_probe_XXXXXX")"
    if ! git init --bare --quiet "$probe_dir" >/dev/null 2>&1 ||
      ! git --git-dir="$probe_dir" fetch --quiet --depth 1 "$repo_url" "$branch_name" >/dev/null 2>&1; then
      rm -rf "$probe_dir"
      probe_dir="$PROBE_UNREACHABLE"
    fi
    PROBE_KEYS+=("$key")
    PROBE_DIRS+=("$probe_dir")
  fi

  if [ "$probe_dir" = "$PROBE_UNREACHABLE" ]; then
    REMOTE_SUBDIR_TYPE="unreachable"
    return 0
  fi

  # Only ever one fetch per probe directory, so FETCH_HEAD is unambiguous.
  REMOTE_SUBDIR_TYPE="$(git --git-dir="$probe_dir" cat-file -t "FETCH_HEAD:$subdir" 2>/dev/null || printf 'none')"
}

# Reject config paths that would escape the repository or be read as options.
#
# Every field gets the leading-'-' check, because a dash-prefixed value is an
# option injection into the git commands built from it. remote_name has the
# widest reach -- 'git remote get-url', 'git remote add', 'git fetch' and
# 'git worktree add' -- and the CLI selector's dash check guards only the
# command line, not the config file. Both local_prefix and src= additionally
# reach 'git subtree --prefix=', where '..' or a leading '/' writes outside the
# tree.
validate_entry_paths() {
  local remote_name="$1" repo_url="$2" branch_name="$3" local_prefix="$4" source_subdir="$5"
  local label value

  for label in "remote:$remote_name" "repo_url:$repo_url" "ref:$branch_name" "prefix:$local_prefix" "src:$source_subdir"; do
    value="${label#*:}"
    case "$value" in
    -*)
      echo "Error [$remote_name]: ${label%%:*} cannot start with '-': $value" >&2
      return 1
      ;;
    esac
  done

  for label in "prefix:$local_prefix" "src:$source_subdir"; do
    value="${label#*:}"
    [ -n "$value" ] || continue
    case "$value" in
    *..*)
      echo "Error [$remote_name]: ${label%%:*} may not contain '..': $value" >&2
      return 1
      ;;
    /*)
      echo "Error [$remote_name]: ${label%%:*} must be a relative path: $value" >&2
      return 1
      ;;
    esac
  done
}

# True when an entry should be processed: either no remotes were named on the
# command line, or this one was among them.
entry_in_scope() {
  local candidate="$1" requested

  [ "${#REQUESTED_REMOTES[@]}" -gt 0 ] || return 0

  for requested in "${REQUESTED_REMOTES[@]}"; do
    [ "$requested" = "$candidate" ] && return 0
  done

  return 1
}

# True when a __split_* branch is one that an in-scope entry could have created.
#
# Matched in full, not by '__split_<remote>_' as a prefix: that prefix also
# matches branches of a remote whose sanitized name starts with this one plus
# '_' -- 'foo' against 'foo.bar', which sanitizes to 'foo_bar' -- so
# 'subtrees.sh foo' would delete refs the run was told to leave alone.
branch_is_in_scope() {
  local branch="$1" candidate
  shift

  for candidate in "$@"; do
    [ -n "$candidate" ] || continue
    [ "$branch" = "$candidate" ] && return 0
  done

  return 1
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
  local pruned=0 branch remote entry_remote entry_prefix san_remote san_prefix
  local in_scope_remotes=() in_scope_branches=()

  # Collect the entries this run is responsible for, so a selective run
  # ('subtrees.sh remoteA') cannot prune refs belonging to entries it was told
  # not to touch.
  # IFS is set per-read: the global IFS excludes the space, so without this the
  # whole line lands in entry_remote and nothing is recognised as in scope.
  while IFS=$' \t' read -r entry_remote _ _ entry_prefix _ <&4; do
    case "$entry_remote" in '' | \#*) continue ;; esac
    [ -n "$entry_prefix" ] || continue
    entry_in_scope "$entry_remote" || continue
    in_scope_remotes+=("$entry_remote")
    # Both names this entry can have left behind. The second is the older
    # format, from when components were sanitized with 'echo' and picked up a
    # stray trailing '_'; listing it keeps those branches collectable without
    # widening the match to a prefix.
    san_remote="$(sanitize_ref_component "$entry_remote")"
    san_prefix="$(sanitize_ref_component "$entry_prefix")"
    in_scope_branches+=("__split_${san_remote}_${san_prefix}")
    in_scope_branches+=("__split_${san_remote}__${san_prefix}_")
  done 4<"$CONFIG_FILE"

  while IFS= read -r branch; do
    [ -n "$branch" ] || continue
    # Scope the sweep only when remotes were named on the command line. A full
    # run must still collect __split_* branches matching no current entry: an
    # entry renamed or removed from the config leaves those behind, and being
    # live refs they keep their upstream history reachable, so the gc below
    # cannot reclaim it.
    if [ "${#REQUESTED_REMOTES[@]}" -gt 0 ]; then
      branch_is_in_scope "$branch" "${in_scope_branches[@]:-}" || continue
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "DRY-RUN: git branch -D $branch"
      pruned=$((pruned + 1))
    elif git branch -D "$branch" >/dev/null 2>&1; then
      echo "  removed split branch: $branch"
      pruned=$((pruned + 1))
    else
      echo "  Warning: could not remove split branch: $branch" >&2
    fi
  done < <(git for-each-ref --format='%(refname:short)' 'refs/heads/__split_*')

  for remote in "${in_scope_remotes[@]:-}"; do
    [ -n "$remote" ] && [ "$remote" != "origin" ] || continue
    git remote get-url "$remote" >/dev/null 2>&1 || continue
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "DRY-RUN: git remote remove $remote"
      pruned=$((pruned + 1))
    elif git remote remove "$remote"; then
      echo "  removed remote: $remote"
      pruned=$((pruned + 1))
    else
      echo "  Warning: could not remove remote: $remote" >&2
    fi
  done

  [ "$pruned" -eq 0 ] && echo "  No scratch refs to prune."

  # Dropping those refs only makes the fetched objects unreachable; gc is what
  # actually reclaims the disk they were holding. Dry-run fetches into a
  # throwaway repo and so leaves nothing behind to collect.
  if [ "$DRY_RUN" -eq 1 ] || [ "$pruned" -eq 0 ]; then
    return 0
  fi

  if [ "$RUN_GC" -eq 0 ]; then
    echo "  Skipping gc (--no-gc); unreachable objects stay on disk until the next gc."
    return 0
  fi

  # --prune=now discards every unreachable object in the repository, including
  # ones this script never created. See the note at the top of the file.
  echo "  Reclaiming unreachable objects (git gc --prune=now)..."
  git gc --prune=now --quiet || echo "  Warning: git gc failed; disk will be reclaimed on the next gc."
}

# Process each line.
#
# Read on fd 3, not stdin: the body runs git fetch, git subtree and git
# worktree, and with the config file on stdin any of them consuming input would
# silently swallow the remaining entries.
while read -r line <&3; do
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

  # Selective processing
  entry_in_scope "$remote_name" || continue

  # Flag handling (extended: src=<subdir> to vendor only that subdirectory).
  # Sliced inside the guard rather than collected into an array first: an entry
  # with no flags leaves the slice empty, and bash 3.2 aborts under 'set -u' on
  # an empty array expansion.
  SKIP_UPDATE=0
  SOURCE_SUBDIR=""
  if [ "${#parts[@]}" -gt 4 ]; then
    for f in "${parts[@]:4}"; do
      case "$f" in
      skip_update) SKIP_UPDATE=1 ;;
      src=*) SOURCE_SUBDIR="${f#src=}" ;;
      esac
    done
  fi

  # Reject paths that escape the repo or read as options. A dangerous config is
  # a hard stop rather than a collected failure: the run should not continue
  # vendoring on the strength of a file that has an entry like this in it.
  validate_entry_paths "$remote_name" "$repo_url" "$branch_name" "$local_prefix" "$SOURCE_SUBDIR" || exit 1

  echo ""
  echo "--- Processing: $local_prefix (remote: $remote_name, ref: $branch_name) ---"

  # Validate the remote ref exists (network check). A missing ref is a config
  # error, not a transient one, so it is recorded and fails the run.
  # --exit-code separates the two causes: 2 means the repo was reachable but has
  # no such ref, anything else (typically 128) means it could not be read.
  # Captured via '||' rather than 'if ! ...', because inside an 'if !' branch $?
  # is the status of the negation, always 0.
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
    # Pre-validate that the subdirectory exists and is a tree. Called bare, not
    # in $(...), so the probe cache survives the call.
    remote_subdir_object_type "$remote_name" "$repo_url" "$branch_name" "$SOURCE_SUBDIR"
    object_type="$REMOTE_SUBDIR_TYPE"
    if [ "$object_type" = "unreachable" ]; then
      echo "ERROR [$remote_name]: could not fetch '$branch_name' from '$repo_url' to validate src='$SOURCE_SUBDIR'." >&2
      FAILED_ENTRIES+=("$remote_name: fetch failed while validating src='$SOURCE_SUBDIR'")
      continue
    fi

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
    sanitized_remote=$(sanitize_ref_component "$remote_name")
    sanitized_prefix=$(sanitize_ref_component "$local_prefix")
    split_branch="__split_${sanitized_remote}_${sanitized_prefix}"
    tmp_wt_template="${TMPDIR:-/tmp}/subtree_${sanitized_remote}_${sanitized_prefix}_XXXXXX"
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "DRY-RUN: tmp_wt=\$(mktemp -d \"$tmp_wt_template\")"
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
      tmp_wt="$(mktemp -d "$tmp_wt_template")"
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
        # Suppressed in dry-run: run_git only printed the command, so there is
        # no result to report and the run ends with "No changes made."
        [ "$DRY_RUN" -eq 1 ] || echo "Subtree update successful."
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
      [ "$DRY_RUN" -eq 1 ] || echo "Subtree added successfully."
    else
      echo "Error adding subtree for $local_prefix. Exiting."
      exit 1
    fi
  fi

done 3<"$CONFIG_FILE"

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
