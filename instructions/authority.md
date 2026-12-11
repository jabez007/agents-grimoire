# Authority when instructions disagree

The skills here come from different authors, and they disagree about when to
write files and when to stop for the user. This rule settles those cases. The
user's current instructions override it. It overrides any skill, agent prompt,
or project default that says otherwise.

## Skill selection

Choose the workflow that matches the requested result, then load supporting
references as needed. Use the registered frontmatter name, such as `prd`,
rather than assuming that the directory name is the invocation name.

- `idea-refine` explores alternative directions while the idea is still open.
- `grilling` challenges a proposed plan or decision when the user wants that
  interview. It does not add an interview to routine implementation.
- `prd` documents requirements. Reuse discovery already completed in the
  conversation; ask only about material gaps, regardless of a minimum question
  count in the skill.
- `strategic-planner` coordinates those phases without repeating them.

Accepted requirements, answers, and test seams carry forward. A new phase or
skill does not reset them. Manual-only workflows require the user's invocation;
their descriptions are not automatic triggers.

For `retro`, use the current conversation unless the user names another session.
Read only that session's available evidence; a missing transcript is a stated
coverage gap, not a reason to search unrelated conversations. Present proposed
improvements in severity order. Running a retrospective does not authorize
editing shared instructions, filing issues, or installing tools.

## Writing and specialist guidance

Apply `unslop` to responses and authored text on every task. When its contents
are absent from context, read its registered `SKILL.md` as a writing reference.
This applies even when its command is manual-only. In Claude Code, Codex, and
Antigravity, a prompt hook supplies the reference automatically. Review the actual draft before sending or writing
it.

For human documentation, read and apply `technical-writing` as a writing
reference when its contents are absent from context. Its command remains
manual-only, just as the `unslop` command does. Reading these two standing
references does not launch a separate workflow or authorize extra files.
Use `writing-for-agents`, when installed, for instruction structure and discovery.
Keep established project terminology, public identifiers, and language-specific
code formatting. The deep-module vocabulary applies to module design; REST APIs
and security trust boundaries keep their established names. Deployment checklists
apply to the target environment, not every development setup.

Change shared skills only during requested skill maintenance. A writing or
retrospective task can propose improvements without applying them. A request
to fix a security finding authorizes the scoped fix; an audit alone does not.
Check current advisories before declaring a dependency version safe.

For requested security reviews, use `security-best-practices` for Python,
JavaScript/TypeScript, and Go. Use `security-review` for Java, PHP, Ruby, and
Rust. Mixed-language reviews use the relevant guidance for each component,
trace shared trust boundaries, and return one report. General debugging does
not trigger either security workflow.

## Files

Write the files the task needs: the code, tests, and docs the user asked you to
change. Create other persistent files only when the user asks for them. That
covers trackers, handoff and memory files, plans, domain glossaries, ADRs, and
reports.

When a skill says to create one of those mid-task, offer it in one sentence and
carry on without it. If the project already has the file, update it when the
task calls for that.

A skill or agent the user invokes by name counts as a request for the files it
exists to produce. A user who runs `domain-modeling` has asked for a domain glossary,
and one who invokes `technical-architect` has asked for `ARCHITECTURE.md` and
its ADRs. Loading a skill or dispatching an agent on your own initiative grants
nothing.

## Domain glossary compatibility

For new domain glossaries, use `GLOSSARY.md` and, for multiple contexts,
`GLOSSARY-MAP.md`. First inspect the project's existing domain docs and pointers.
If it uses legacy `CONTEXT.md` or `CONTEXT-MAP.md` for that purpose, read and
update those files in place. Follow their context locations and existing ADR
layout. A new skill version does not authorize renaming project documents or
creating a parallel glossary. A file named `CONTEXT.md` that is a session note
or general project guide is not automatically a domain glossary.

When both conventions exist, follow the project's explicit pointer. If none
settles which glossary is canonical and the contents conflict, resolve that
choice before editing. Existing glossaries keep their format unless a format
change is requested; new ones use `domain-modeling/GLOSSARY-FORMAT.md`.

## Missing skills

The `tdd` skill defers refactoring to a `code-review` skill. That skill isn't
installed, and a CLI's built-in `/code-review` command is not it. Read the
reference as the review stage. Under `forge-master`, that is
`paranoid-reviewer`. Otherwise, refactor in a separate pass after the tests
pass. The executor performs refactoring and reruns affected checks; the reviewer
reports findings without editing files.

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
