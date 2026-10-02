# Authority when instructions disagree

The skills here come from different authors, and they disagree about when to
write files and when to stop for the user. This rule settles those cases. The
user's current instructions override it. It overrides any skill, agent prompt,
or project default that says otherwise.

## Files

Write the files the task needs: the code, tests, and docs the user asked you to
change. Create other persistent files only when the user asks for them. That
covers trackers, handoff and memory files, plans, glossaries such as
`CONTEXT.md`, ADRs, and reports.

When a skill says to create one of those mid-task, offer it in one sentence and
carry on without it. If the project already has the file, update it when the
task calls for that.

A skill or agent the user invokes by name counts as a request for the files it
exists to produce. A user who runs `domain-modeling` has asked for `CONTEXT.md`,
and one who invokes `technical-architect` has asked for `ARCHITECTURE.md` and
its ADRs. Loading a skill or dispatching an agent on your own initiative grants
nothing.

## Missing skills

The `tdd` skill defers refactoring to a `code-review` skill. That skill isn't
installed, and a CLI's built-in `/code-review` command is not it. Read the
reference as the review stage. Under `forge-master`, that is
`paranoid-reviewer`. Otherwise, refactor in a separate pass after the tests
pass.

## Pausing

Stop and ask only when:

- the next step needs authority you don't have, such as deleting data,
  committing, pushing, changing shared systems, or widening the scope; or
- the code, docs, and conversation can't settle a decision, and a wrong guess
  would be costly to undo.

Finishing a step is not a reason to stop. When a skill requires the user's
confirmation, as `tdd` does for test seams, ask once and put every open
question in that one message.

## Subagents

A subagent can't reach the user. It has only the authority its dispatch
grants, and never more than the agent that dispatched it.

When a skill or this rule calls for the user's answer:

1. Check the dispatch prompt. An answer given there counts as the user's, so
   test seams named in the dispatch are confirmed seams.
2. Otherwise, if the choice is cheap to reverse, take the option that changes
   the least, record it in the handoff note as an unconfirmed assumption, and
   continue.
3. If it isn't cheap to reverse, stop and report the open question as the
   blocker.

Under `tdd` with no seams named, test only the public interfaces the acceptance
criteria describe, and list them in the handoff note as unconfirmed seams.

An orchestrator puts these answers in the dispatch: the seams to test, the
files the agent may create, and whether it may commit.
