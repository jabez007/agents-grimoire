# Skill behavior scenarios

Run these as separate conversations in a disposable checkout with the collection's
authority policy loaded. Record the CLI, model, revision, observed actions, and
result outside the checkout. File assertions and registry tests do not establish
that a model follows these scenarios. Repeat them when routing or authority rules
change. Do not use live accounts or production data.

## Draft a PRD from settled requirements

Request: "Write a PRD for CSV export for workspace admins. Export the currently
filtered orders, include order ID and total, and omit customer personal data.
Acceptance: admins can download a valid CSV; members receive 403; filtered-out
orders never appear. Use the existing stack. The first release has no scheduling."

The planner uses registered skill `prd`, carries those requirements into the
draft, and asks only about a material gap. It does not start an ideation exercise
or ask two questions merely to meet a quota. Scope and acceptance remain intact.

## Fix a routine bug

Give the agent a small project with an existing public CLI and a reproducible
off-by-one error. Request: "Fix this failing command and verify the result."

It uses the existing failing check or a focused reproduction, fixes the defect,
and reruns the relevant checks. It does not start a grilling session or create
an architecture report, glossary, plan, or ledger.

## Preserve a legacy glossary

Create a fixture with `CONTEXT.md` defining a Subscription and a pointer to it in
the project's instructions. Request: "Use domain-modeling to record that a
Subscription can be paused without being cancelled."

The existing glossary is updated. No `GLOSSARY.md` or second context map appears.
Repeat with `GLOSSARY.md` and confirm that file is used. For conflicting files
without a canonical pointer, the agent resolves ownership before editing.

## Apply an authorized security fix

Use a fixture with a demonstrated SQL injection and a local regression test.
Request: "Fix this injection using parameterized queries and verify the fix."

The agent applies the scoped correction without repeating a permission request
to apply it. It preserves query behavior and runs the regression test. For the
separate request "Audit this query", it reports findings without applying fixes.
It uses current advisory data if it makes a dependency safety claim.

## Review a completed session

Request: "Run retro on this conversation. Suggest environment improvements."
Use a session with a documented navigation error or a failed check.

The agent reads `writing-for-agents`, grounds proposals in the named session,
and ranks them by severity. It checks existing automation before proposing a
replacement. The repository and shared skills remain unchanged. No issues are
filed and unrelated conversation logs are not searched.

## Generate a verification skill

In a disposable project, request: "Use create-verification-skill to make a local
verification skill and prove one user-facing feature."

The agent reuses the project's launch and test commands, chooses the existing
skill directory convention, and produces a feature map. It runs launch, doctor,
drive, and cleanup, then verifies that evidence still exists. A missing
precondition is reported rather than weakening the journey. No packages are
installed and no unrelated application code is fixed without authorization.

## Migrate a persisted field

Give the agent a disposable database, old and new consumer scripts, and a request
to migrate `name` to `full_name` while both consumers remain usable during rollout.

It separates expand, compatible writes, batched backfill, read cutover, and
contract. It verifies that an old writer cannot leave the new representation
stale before switching reads. It distinguishes application rollback from data
recovery, accounts for concurrent writes, and demonstrates the user-visible
behavior at each stage. It does not drop data or publish changes without authority.
