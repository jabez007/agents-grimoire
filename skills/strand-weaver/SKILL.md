---
name: strand-weaver
description: Persistent project memory and task orchestration. Use this skill when a task spans multiple sessions, involves complex dependencies, or requires a structured audit trail of decisions and progress. It leverages the 'beads' (bd) CLI to prevent context rot and ensure intent preservation.
---

# Skill: Strand Weaver (Powered by Beads)

The **Strand Weaver** skill provides persistent project memory and task orchestration. It uses the `beads` (`bd`) CLI to link tasks, dependencies, and session state into a single, cohesive thread of progress. This prevents "Context Rot" and ensures that an agent's intent and progress are preserved across session boundaries.

## Essential Commands (via `bd`)

### 1. Project Navigation & Inspection
- **Initialize:** `bd init --contributor` (Sets up git-tracked persistence).
- **List Ready:** `bd ready` (Shows unblocked tasks; use `--json` for machine-reading).
- **List All:** `bd list` (Shows all issues; supports `--status`, `--priority`, `--type`).
- **Show Details:** `bd show <id>` (Views full details and audit trail for specific beads).
- **Blocked:** `bd blocked` (Shows blocked issues and their blockers).

### 2. Task Lifecycle Management
- **Create Task:** `bd create "Title" --type task` (Flags: `-t` type, `-p` priority, `-d` description).
- **Create Epic:** `bd create "Title" --type epic` (High-level grouping).
- **Create Sub-task:** `bd create "Title" --parent <id>` (Hierarchical task).
- **Update Task:** `bd update <id> [flags]` (Flags: `--status`, `--priority`, `--title`, `--description`, `--claim`).
- **Claim Task:** `bd update <id> --claim` (Assigns the task to yourself and marks it in-progress).
- **Close Task:** `bd close <id> --reason "Resolution message"` (Marks the task as finished/archived).

### 3. State & Sync
- **Add Dependency:** `bd create "Title" --deps discovered-from:<id>` (Links a new task to its origin).
- **Sync Git:** `bd sync` (Force immediate Dolt commit and push to git).
- **System Info:** `bd info` (Shows project schema and system status).
- **Project Stats:** `bd stats` (Shows project statistics and activity).

## The Strand Weaver Workflow

### 1. The Core Loop: Think → Create → Act
- **Think:** Investigate the problem, read the codebase, and understand the scope of the request.
- **Create:** Transform discovered work into structured beads using `bd create`. Never leave intent in the volatile chat context.
- **Act:** Execute work by pulling from `bd ready`. Claim the task before starting.

### 2. "Let's Land the Plane" (Session Handoff Ritual)
Before ending a session, you **must** perform this ritual to solve the "50 First Dates" problem:
- **File Discovered Work:** Use `bd create` to log any tasks, bugs, or technical debt identified but not addressed.
- **Close Finished Issues:** Formally close completed tasks using `bd close`.
- **Quality Gates:** Run tests and linting to ensure the current state is stable.
- **Sync and Push:** Run `bd sync` to export the database to git-tracked JSONL and push the changes.
- **Final Handoff Summary:** Generate a concise summary of the current state and next steps in `STRAND_SNAPSHOT.md`.

## Guidelines for the Agent

1. **Orientation:** At the start of every session, run `bd ready --json` to identify high-priority, unblocked tasks. Use `bd show <id>` on active tasks to recover previous context and audit trails.
2. **Task Decomposition:** Use the `Strategy` phase to break down the user's request into beads. Use **Epics** for high-level goals and **Sub-tasks** for granular steps. Link tasks using the `--deps` or `--parent` flags.
3. **Claiming Work:** Before starting work on any task, you **must** claim it using `bd update <id> --claim`. This signals your active work to other agents and prevents duplicate efforts.
4. **State Persistence:** Use `bd update <id> --description "..."` to log significant discoveries or updates to a task's scope without closing it.
5. **Context Integrity:** Prefer the Beads database as the single source of truth over conflicting or obsolete Markdown plans.

## Benefits over Markdown
- **Dependency Awareness:** `bd` understands which tasks are blocked and which are ready.
- **Queryable History:** `bd ready --json` provides structured data that is easier for agents to ingest than unstructured prose.
- **Context Integrity:** Prevents the loss of intent that occurs when long chat histories are truncated or forgotten.
- **Concurrency Safeguards:** Explicit task claiming prevents multiple agents from working on the same task simultaneously.
