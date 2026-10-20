---
name: deprecation-and-migration
description: Plan and carry out API, dependency, or persisted-data migrations while consumers remain compatible. Use for deprecation plans, expand/contract rollouts, or replacing an existing interface.
metadata:
  origin: addyosmani/agent-skills
---

# Deprecation and migration

Move consumers to a replacement in independently verifiable stages. Keep each
stage compatible with the readers, writers, and deployed versions still in use.

This collection adapts Addy Osmani's
[migration guidance](https://github.com/addyosmani/agent-skills/blob/aeac41d4d005999432bb7312f7ff06383a91d59d/skills/deprecation-and-migration/SKILL.md).
The retained notice is in `licenses/addyosmani-agent-skills.txt` in this collection.

## Establish the migration contract

Identify the behavior the replacement must preserve and the reason to migrate.
Read the existing schema, public interfaces, deployment workflow, and migration
tools. Find consumers, including background jobs, integrations, old application
versions, and scripts that access persisted data directly. Treat undocumented
observable behavior as a compatibility question to verify.

Use the existing task or conversation for the sequence and evidence. Add a
separate migration plan or ledger only when requested or already canonical.
Reuse accepted decisions and existing project checks. Ask about unresolved
ownership, compatibility, or operational constraints that the repo cannot settle.

Distinguish the requested work: a plan, a local implementation, or an authorized
rollout. A migration request alone grants no additional authority to drop data,
change shared systems, commit, or publish. Name destructive or irreversible steps
before they are reached.

## Expand, migrate, and contract

Choose increments using the local `incremental-implementation` skill. For an API
or dependency, provide a compatible adapter or route where needed, migrate known
consumers, and verify them before retiring the old interface. For persisted data,
use additive schema stages before destructive changes.

A column migration from `name` to `full_name` illustrates the sequence:

1. Add the new field without removing the old one. Check the migration's actual
   locking, validation, storage, and deployment behavior; an additive change can
   still disrupt a running system.
2. Establish compatible writes. New code may write both fields, or the database
   may maintain them. Old writers remain a risk until retired or synchronized.
   Application dual writes alone do not keep data correct while an older writer
   can update only the old field. Define the authoritative representation and
   what happens if a partial write fails.
3. Backfill with the project's supported tooling in bounded batches. Preserve
   concurrent updates and newer values through transaction, locking, version,
   or conditional-update rules appropriate to the store. A backfill that finishes
   once does not protect against later writes from old code.
4. Verify completeness and consistency, then switch reads. Keep writes compatible
   for the rollback window. Exercise old and new consumers, including failures
   and retries, against the same stored values.
5. Retire old consumers, confirm usage has stopped, and finish the compatibility
   window. Stop writing the old representation before an independently deployed
   contract step removes it, when that ordering fits the schema constraints.
   Remove obsolete adapters, tests, and docs only after their behavior is no
   longer required.

Feature flags can separate deploy from cutover. A flag does not synchronize two
representations or undo a backfill. For large indexes or data movement, use the
database's supported online operations and measure their impact.

## Verify rollback and recovery separately

State what can be reversed at each stage. Rolling application code back can
restore old reads while compatible data is still present. A reverse schema
migration does not necessarily restore removed or transformed data.

Use a tested down migration where it faithfully reverses the operation. For
irreversible transformations, define the backup, restore, replay, or forward-fix
procedure instead. Verify it with disposable data representative of the change.
Do not promise rollback merely because the tool offers a rollback command.

## Prove the consumer behavior

At each stage, exercise the real interfaces against the same persisted state.
Check mixed-version reads and writes, concurrent changes, retries, and partial
failure where they determine correctness. Use the project's installed tools and
fixtures. Report live rollout steps separately from local proof.

Before removal, establish zero remaining use through the evidence available for
that interface: caller analysis, integration checks, traffic, jobs, or logs.
Define any consumer notice and support window from the actual audience and
contract, rather than imposing a universal deadline.

Finish with stages completed, checks and results, recovery limits, remaining
consumers, and the next rollout step. Leave unverified or unauthorized rollout
steps explicit.
