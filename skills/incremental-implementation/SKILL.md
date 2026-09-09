---
name: incremental-implementation
description: Deliver a feature, migration, or refactor in working increments when later steps depend on feedback from earlier ones. Use for staged implementation or uncertain integration work; routine edits do not need a slicing plan.
---

# Incremental implementation

Choose increments by what you can learn and verify. File count, line count,
and commit count do not define a useful increment.

## Establish the next result

Use the request, accepted plan, and current repository state to identify the
remaining outcome. Reuse decisions already made. Ask only for missing information
that materially affects scope, behavior, or authority and cannot be found locally.

For the next increment, state the observable result and how you will check it.
Keep this brief in the conversation or the project's existing work tracker.
Do not introduce a separate planning file or ledger just to follow this skill.

## Choose an increment that resolves uncertainty

Prefer a small path through the components needed to produce working behavior.
For example, deliver one usable filter from the UI through the query and back,
then add further filter combinations after that path works.

When a risky assumption determines the approach, test it first. A disposable
experiment can establish feasibility, but does not count as a delivered feature.
Preparatory schema, build, or interface changes may stand alone when they have
their own verification and leave existing behavior usable.

Plan the current increment concretely and later work only as far as needed to
understand dependencies. Let evidence change the implementation order without
silently changing the accepted requirements.

## Implement and check the real boundary

Complete the chosen result before expanding. Include the error and compatibility
behavior needed for that result; a happy path alone may not be usable.

Use the project's established checks. When adding tests, observe public behavior
and derive expected results from requirements or known examples, rather than
repeating the implementation. If test-first work is requested or required by the
project, alternate a failing behavioral test with the code that makes it pass.

When components share an interface, use the existing authoritative contract and
check their interaction. Separate passing tests for a mock consumer and a real
provider do not establish that they agree. At serialization or persistence
boundaries, check actual values as well as types.

For changes that depend on timing, browser state, process cleanup, or another
runtime condition, exercise that condition with the actual code where feasible.
If the environment prevents this, identify the unverified behavior explicitly.

Run focused checks while implementing, then broader checks when the affected
behavior or project requirements justify them. Reuse passing evidence while its
code, inputs, and environment remain applicable. Diagnose a failed check before
building work that depends on it, distinguishing existing failures from new ones.

## Continue within the agreed scope

Proceed to the next increment after verification; completion of an increment is
not itself a reason to request permission. Resolve routine implementation
problems locally. Ask when proceeding requires a material scope change, missing
authority, or a decision whose answer cannot be established from the evidence.

Choose feature flags or compatibility stages when unfinished work must coexist
with deployed behavior. For data changes, consider recovery and compatibility
with existing readers and writers; a reverse migration alone may not recover data.

Use the project's collaboration and version-control workflow. Choose delegation,
branches, and commit boundaries to fit the work. This skill grants no additional
authority to commit, push, or change shared systems; use the user's existing
authorization.

Finish with the delivered behavior, checks and results, and any remaining work or
unverified assumptions. An intermediate success does not complete the whole task.
