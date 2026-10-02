---
name: strand-weaver
description: Safely use an existing Beads task ledger for persistent project memory and dependency-aware coordination. Use when the user explicitly asks for Beads, the current project has an active .beads workspace, or a large multi-session or dependency-heavy task would benefit from a one-time Beads adoption offer. Never initialize Beads without explicit approval.
---

# Strand Weaver

Strand Weaver is a policy layer for working with an existing Beads (`bd`)
workspace. Beads supplies the version-specific workflow; this skill supplies the
authority, coordination, and handoff rules that keep agents from changing a
project merely because the skill was discovered.

## Activation preflight

Perform these checks before reading or changing the ledger:

1. Verify the CLI with `command -v bd` and `bd version`.
2. Run `bd where` from the project directory.
3. If there is no active workspace, stop the Beads workflow and report that
   fact. Do not run `bd init`, install packages, create hooks, or modify agent
   instruction files unless the user explicitly authorizes project adoption.
4. In an active workspace, run `bd prime`. Treat its output and the project's
   checked-in instructions as the source of truth for commands supported by the
   installed Beads version.

## Adoption offer for complex work

If no workspace exists, offer Beads once when the requested work is likely to:

- span more than one session;
- split into several dependent workstreams or parallel agents; or
- need a durable audit trail of decisions, blockers, and verification.

Ask one concise question before task decomposition, for example: "This looks
large enough to benefit from persistent Beads tracking. Would you like me to set
it up for this project?" Mention whether the `bd` CLI is missing and that
adoption can create `.beads/`, agent instructions, hooks, and a git commit.

The default is **no adoption**. If the user declines, does not answer a
non-blocking prompt, or the harness cannot ask, continue the task without Beads.
Do not ask again in the same session unless the user reopens the choice or the
scope materially expands. Simple, single-session work should not trigger the
offer.

For a user-authorized new adoption, use `bd init --non-interactive --quiet` and
explain that it can create `.beads/`, update agent instructions, install hooks,
and create a git commit.
For a clone of a project that already tracks Beads, prefer the recovery or
bootstrap path reported by `bd prime`, `bd doctor`, or `bd bootstrap`. Never use
an interactive initialization wizard from a non-interactive agent run.

## Authority rules

- Ledger writes require the same authorization as other project-file writes.
  Read-only requests permit `bd where`, `bd prime`, `bd ready`, `bd list`,
  `bd show`, `bd blocked`, and `bd status`, but not create, update, claim, close,
  remember, initialize, or configuration commands.
- Do not commit, push git branches, run `bd dolt push` or `bd dolt pull`, alter
  remotes, or install hooks unless the user or orchestrator explicitly grants
  that authority. A configured remote is not permission.
- Current user instructions override Beads profiles and project defaults.
- Do not duplicate an active Beads ledger in `STRAND_SNAPSHOT.md`, `TASKS.md`,
  `plan.md`, or `MEMORY.md`. Create a Markdown handoff only when the user asks
  for one or the project explicitly designates it as the canonical store.

## Agent workflow

Use JSON output for commands whose output an agent will parse:

```bash
bd ready --json
bd show <id> --json
bd blocked --json
bd status --json
```

Before starting tracked implementation work:

1. Inspect the selected issue and its blockers.
2. Confirm the task is within the user's requested scope.
3. Ensure each concurrent worker has a distinct `BEADS_ACTOR`. The orchestrator
   should assign a stable session or worker identifier; the default OS or git
   identity is not sufficient when several agents share an account.
4. Claim atomically with `bd update <id> --claim --json`. If the claim fails,
   do not work the task. A successful claim coordinates ledger ownership only;
   use isolated worktrees or other repository-level coordination as needed.

Create work only when it belongs in the authorized project ledger:

```bash
bd create "Title" --type task --description "Scope and rationale" --json
bd create "Title" --type epic --description "Outcome and boundaries" --json
bd create "Title" --parent <id> --description "Scoped sub-task" --json
bd create "Title" --deps discovered-from:<id> --description "Discovered work" --json
```

Preserve the original requirements. Record progress or discoveries with
`bd note`, `bd update <id> --append-notes "..." --json`, or another field
recommended by `bd prime`; do not replace `--description` merely to append a
session update. Use `bd remember` only for durable project knowledge rather
than task status.

Close only work that this session actually completed and verified:

```bash
bd close <id> --reason "Verified result" --json
```

Do not close an issue to make a handoff look tidy. Leave incomplete work open or
in progress and append a precise note containing the current state, evidence,
blockers, and next executable step.

When an orchestrator dispatched the task and reserves closing for itself, leave
it open and append the handoff note instead. The orchestrator closes it after
the review it requires approves the work.

## Session handoff

Before ending tracked work:

1. Append material progress and decisions to the active issue without replacing
   its description.
2. Create discovered issues only when they are concrete, in scope, and useful
   to the project; link them with `discovered-from`.
3. Close only verified completed issues.
4. Run the relevant quality gates and record their exact results.
5. Report remaining ready and blocked work using JSON-backed ledger queries.
6. Report any commit, git push, or Dolt synchronization commands that remain.
   Execute them only when explicitly authorized.

The final response should identify the active issue IDs, changes made,
verification evidence, blockers, and next step. The Beads ledger remains the
canonical persistent handoff when it is active.

## Failure modes

- **`bd` missing or unhealthy:** Report the failed check and provide installation
  guidance; do not install it automatically.
- **No workspace:** For eligible complex work, offer adoption once. Otherwise,
  or when adoption is not approved, continue the user's task without Beads.
- **Read-only or sandboxed worker:** Use read commands only, or pass findings to
  an authorized orchestrator.
- **Claim conflict:** Stop work on that issue and select different ready work or
  report the conflict.
- **Command drift:** Re-run `bd prime` and command help. Do not guess an obsolete
  command from this skill.
- **Remote or merge failure:** Preserve local state and report the recovery path;
  do not force, reset, or overwrite remote state.
