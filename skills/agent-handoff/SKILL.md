---
name: agent-handoff
description: Compresses the current session context and intent into a structured handoff document. Use at the end of a session or when switching tasks to ensure continuity.
---

# Agent Handoff

## Overview

The `agent-handoff` skill ensures that context, decisions, and momentum are preserved between sessions. It prevents context rot by explicitly documenting what has been done, what is currently in progress, and what the next immediate steps are.

## When to Use

- At the end of a work session.
- When reaching a significant milestone.
- When shifting focus to a completely different part of the project.
- When hitting context limits and needing to "re-base" the conversation.

## The Handoff Structure

A handoff document should be created as a new `bead` using the `strand-weaver` (beads) system if available, or as a markdown note.

### 1. The Core Objective
What was the primary goal of this session? (e.g., "Implementing the OAuth2 login flow").

### 2. State of the Union
- **Completed**: List concrete tasks finished (e.g., "Database schema updated", "Tests for auth service passing").
- **In Progress**: What is currently being worked on? Where did the work stop? (e.g., "Midway through refactoring the JWT interceptor").
- **Blocked**: Are there any unresolved questions or missing resources?

### 3. Decisions & Rationale
List any significant architectural or technical decisions made during the session.
- Rationale for choice of libraries or patterns.
- Refer to any ADRs created.

### 4. The Next Immediate Step
What is the very next command or file edit the next session should perform?
- **Bad**: "Continue auth."
- **Good**: "Run `npm test src/auth/jwt.spec.ts` and fix the failing expiration test."

## Handoff Protocol

1. **Review History**: Briefly scan the session's actions.
2. **Synthesize**: Group related changes into a cohesive narrative.
3. **Compress**: Be technical and direct. Avoid conversational filler.
4. **Package**:
   - If `strand-weaver` is active: Run `bd bead "Handoff: [Summary]"` with the compressed notes.
   - If not: Write the handoff to `MEMORY.md` or a session log.

## Principles of Continuity

1. **Be Specific**: Vague handoffs cause hesitation. Use file paths and line numbers.
2. **Assume Competence**: Focus on *what* needs to be done.
3. **Preserve Intent**: Document the reasoning behind detours or specific paths taken.
4. **Efficiency**: A good handoff allows the next session to focus only on the current state.
