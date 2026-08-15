---
name: agent-handoff
description: Compress the current session's state, evidence, decisions, and next step for another agent or session. Use at a session boundary, before compaction, or when switching tasks. Persist the handoff only in the project's already-authorized canonical store.
---

# Agent Handoff

Create a concise continuation package that lets the next agent resume without
reconstructing the session. A handoff summarizes work; it does not grant
permission to create a tracker, write a new file, commit, or push.

## Choose the destination

1. If `bd where` succeeds and the `strand-weaver` skill is active, use the
   existing Beads issue as the canonical persistent handoff.
2. If the project designates another tracker or handoff file, use that existing
   destination.
3. Otherwise, return the handoff in the final response. Do not create
   `MEMORY.md`, `STRAND_SNAPSHOT.md`, or another repository file unless the user
   explicitly requests it.

Do not duplicate the same handoff across stores. If Beads is unavailable, keep
working without it unless the user authorizes adoption; do not run `bd init` as
part of a handoff.

## Handoff content

Include only information needed to resume:

### Objective

State the requested outcome and the boundaries that still govern the work.

### Current state

- **Completed:** Concrete changes and artifacts that now exist.
- **In progress:** The exact stopping point, including active issue or branch.
- **Blocked:** Missing input, failed dependency, or external condition.

### Decisions and rationale

Record decisions that constrain the next step. Link existing ADRs or project
documents rather than copying them.

### Verification evidence

List the exact checks run and their results. Separate verified behavior from
assumptions and remaining live or environmental validation.

### Next executable step

Name the next file, command, or decision. Prefer `Run npm test -- auth.spec.ts`
over `Continue auth`.

## Beads-backed handoff

When an authorized active issue exists, preserve its original description and
append the handoff as notes using the current command recommended by `bd prime`,
for example:

```bash
bd update <id> --append-notes "<compressed handoff>" --json
```

Leave incomplete work open or in progress. Close it only when its acceptance
criteria are met and verified:

```bash
bd close <id> --reason "<verified result>" --json
```

If no active issue exists, create one only when it represents real remaining
work and ledger writes are authorized. Use `bd remember` only for durable
project knowledge, not transient session status.

Do not commit, push, or synchronize remotes during handoff unless the user or
orchestrator explicitly authorized those operations.

## Quality bar

- Be specific enough that another agent can act without asking what happened.
- Be brief enough that status does not bury the next step.
- Preserve intent, evidence, and unresolved uncertainty.
- Never claim a test passed, issue closed, or remote synchronized without
  confirming it.
