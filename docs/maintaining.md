# Maintaining the grimoire

This file holds the upkeep notes for this repository: how vendored skills are
updated, what each adaptation was reviewed against, and which client versions
were verified. Users installing the grimoire need only the [README](../README.md).

## Updating vendored skills

The complete import catalog is [subtrees.cfg](../.devops/scripts/subtrees.cfg).
Its entries specify upstream paths and update exceptions. Tracked workflow bodies
and supporting references, including ECC's two skill files, stay unmodified. The
six manual skills carry local client invocation metadata in their frontmatter and
Codex sidecars. Preserve those metadata overlays when updating from upstream.

The frozen `blast-radius`, `create-verification-skill`,
`deprecation-and-migration`, `idea-refine`, `security-review`, and
`security-best-practices` entries are locally maintained adaptations. Other
conflicts are settled by the authority policy or agent prompts.

Start with a clean working tree and choose the source group to update:

```bash
# Matt Pocock
.devops/scripts/subtrees.sh --no-gc \
  mattpocock-tdd mattpocock-diagnosing-bugs mattpocock-improve-codebase-architecture \
  mattpocock-codebase-design mattpocock-domain-modeling mattpocock-grilling

# pstack's tracked imports
.devops/scripts/subtrees.sh --no-gc pstack-technical-writing pstack-unslop

# ECC
.devops/scripts/subtrees.sh --no-gc ecc-api-design ecc-deployment-patterns
```

Updates create local subtree commits. Review the imported changes and run
`./tests/verify.sh` before pushing. `--no-gc` preserves unrelated unreachable Git
objects. Recheck the upstream license notices when updating; the subtree script
does not refresh the separately retained copies in [`licenses/`](../licenses/).

`blast-radius` is frozen with `skip_update` because its local copy removes
references to pstack skills that are not included here. Review upstream changes
and reconcile those references before clearing the flag.

The `retro` and `writing-for-agents` imports are pinned snapshots with
supporting files. `retro` also carries local invocation metadata. They have no
subtree ancestry yet and use `skip_update`. Refresh them by reviewing and copying
the complete upstream directory. Preserve local invocation metadata, then update
the pinned ref in `subtrees.cfg`. Creating subtree ancestry would require separate
Git commits; setup does not create those commits.

## Adaptation review history

The deferred `frontend-design` update was reviewed at
[`dbd4588`](https://github.com/anthropics/skills/commit/dbd4588f9e1033efb41dad4bef2f7947c8993d44)
and imported without local edits. It allows a single type family, adds line-length
guidance, and distinguishes motion that responds to an action from decorative
animation. Its subject clarification applies when the brief lacks that context.

The `idea-refine` adaptation was reviewed against
[`aeac41d`](https://github.com/addyosmani/agent-skills/commit/aeac41d4d005999432bb7312f7ff06383a91d59d).
It adopts the upstream workflow boundaries using this collection's `grilling`
and `prd` skills. It reuses established discovery and each client's available
tools. The upstream `interview-me` and `spec-driven-development` dependencies
are not required. The added upstream rationalization table repeats existing
guidance and is omitted.

The adapted `security-review` is based on GitHub's
[`613efc8`](https://github.com/github/awesome-copilot/commit/613efc8c21d9b3ce642dff361d17006cd9967e28).
It replaces the static vulnerable-package watchlist and version-specific report
examples with current advisory evidence. Language patterns are investigation
leads that need a verified exploit path. Reviews propose fixes, while requests
to fix findings authorize the scoped changes and verification.

`security-best-practices` retains its upstream language references and adds the
shared scanner reference and runner locally. Its reviewed source is
[`49f948f`](https://github.com/openai/skills/commit/49f948faa9258a0c61caceaf225e179651397431).
The import is frozen so upstream updates receive review alongside this addition.
The runner was verified with Gitleaks 8.30.1.

The six Matt imports were reviewed together at
[`5beb35b`](https://github.com/mattpocock/skills/commit/5beb35b040e3de97e54fa9e386d7e42d15c295c2).
They use `GLOSSARY.md` for new domain glossaries. The authority policy preserves
existing projects' `CONTEXT.md` and `CONTEXT-MAP.md` conventions without creating
duplicate glossaries or renaming project files. The pstack writing pair was reviewed
at [`88d4751`](https://github.com/cursor/plugins/commit/88d47514b82e7c44f00f2b2a72ff6dd12158038c).

The two pilot adaptations, `create-verification-skill` and
`deprecation-and-migration`, record their source revisions and frozen update
entries in `subtrees.cfg`. The verification generator uses the project's local
skill convention and keeps prerequisite fixes within the requested scope. The
migration skill checks mixed-version writers and distinguishes application
rollback from data recovery.

## Verified client versions

### OpenCode 2

OpenCode 2.5.1 was verified offline with `tests/skill-invocation-native.py`
and with a fresh `setup.sh --only=opencode` run in a container. It reads the 1.x
`opencode.json` that setup writes:

- The global `AGENTS.md` and the files in the `instructions` list reach the model
  as `Instructions from:` blocks.
- The 1.x `mcp` entries become `mcp.servers` entries. A stdio server connects,
  and its tools are offered through the Code Mode `execute` tool's catalog rather
  than as direct tool definitions.
- All generated agents load as subagents. A legacy `task: deny` permission
  becomes a `subagent` deny.
- The generated `commit` command loads, and its `` !`command` `` lines use the
  supported shell substitution syntax.
- Manual skills are omitted from automatic guidance and expand on explicit
  activation through `POST /api/experimental/session/:sessionID/skill`.

Without network access, OpenCode 2.5.1 finds no route to catalog models such as
`openai/gpt-4.1`. With network access, one such probe was answered by OpenCode's
hosted free models instead of the localhost provider. Fixtures therefore define a
custom `@ai-sdk/openai-compatible` provider and set
`OPENCODE_DISABLE_FREE_MODELS=true`.

The earlier beta `0.0.0-beta-19271` ignored configured `instructions` lists.
Repeat these checks after client upgrades.

### Manual skill invocation

`tests/skill-invocation-native.py` was last verified with Codex 0.163.0, Claude
Code 2.1.304, and OpenCode 2.5.1.

### MemPalace

MemPalace 3.11.0 was exercised through real uv installation, repeat setup, and
MCP `initialize` and `tools/list` calls in an isolated home. Codex and Claude
recognized the generated registrations, and OpenCode 1.x connected to the server.
Codex also recognized all three generated hooks and required explicit trust.
Antigravity and Pi have configuration-fixture coverage, without live
client verification. These checks do not assess memory retrieval quality.
On 2026-11-25, `tests/mempalace-native.py` passed against an installed
`3.12.0+grimoire.1`.

The temporary `3.12.0+grimoire.1` build adds Codex `item_completed` parsing while
retaining the official miner and its source identities. The builder renames
upstream's `_try_codex_jsonl` to `_upstream_try_codex_jsonl` and installs a
wrapper that tries the backport first, so upstream's `response_item` fallback
from 3.12.0 still applies. On 2026-11-25, 149 of 153 local Codex rollouts parsed
with the patched build and 122 with official 3.12.0. `mcp/build-mempalace.py`
verifies the base wheel SHA-256, updates the local version and wheel records, and
packages `mcp/mempalace_codex.py`. Its receipt records the base hash and upstream
PR revision. No model or palace access occurs during the build.

Run `python3 tests/mempalace-backport.py` for offline parser and wheel checks.
`python3 tests/mempalace-native.py --bin-dir ~/.local/bin` exercises both Codex
event formats, Claude capture, repeated imports, and all three lifecycle hooks
against synthetic transcripts and temporary storage. Replace the local build
with an official release only after those tests pass, then remove the builder
and parser backport together. Existing MCP processes require a reconnect to load
the new runtime.

Under 3.11.0, a stdio MCP process could keep the palace writer lease after a
mining call, including a dry run. The 3.12.0 release notes say stdio servers now
release the lease after each mutating call (#2769, #2909). If a CLI backfill
still reports the lease held, reconnect the idle MemPalace server before
retrying the pending capture.

## Updating human oversight tools

Start with the pins in [install-human-oversight.py](../plugins/install-human-oversight.py)
and the sources in the [evaluation](human-oversight-evaluation.md). Resolve the
release tag to its commit. Check the package layout, release notes, license
files, and any new hooks, network requests, or dependencies. Keep the native
Floorplan plugin version in sync with the pin so client caches can advance.
For Hunk, verify the runtime and skill from the same release. When moving the
Hunk pin, update the version in the guide's `hunk update` command. For Archify,
preserve applicable notices and recheck the installation-time adaptations to
`SKILL.md` against the exact source. The installer rejects a changed layout
before replacing an existing package. Increment `BUNDLE_FORMAT` if you change
the installed layout or adaptation without moving an upstream pin. A format
change requires Git and a refetch even when the pinned commit stays the same.

Run `./tests/verify.sh` and repeat the relevant [manual acceptance checks](human-oversight.md#manual-acceptance).
Update the compatibility and evidence records with the results. Check
Floorplan registration in a fresh profile and upgrade it in a profile that
already holds the previous release.

## Pilot fixtures

The pilot verification output is packaged under
[`tests/fixtures/verify-grimoire`](../tests/fixtures/verify-grimoire/SKILL.md).
`python3 tests/skill-pilot-smoke.py` copies it into a disposable project's local
skill directory, drives the real setup script in an isolated home, and checks
that evidence survives cleanup. Pi's discovery executable is a stub, so this
does not prove that a live Pi runtime loads the installed instructions.

The same command runs a SQLite migration pilot with separate old and new
consumers. It demonstrates stale data from an unsynchronized old writer,
compatible writes through a backfill and read cutover, a destructive contract
step, and recovery from a backup. It does not establish production lock behavior,
concurrent transaction safety, or live rollout readiness.

[`tests/skill-scenarios.md`](../tests/skill-scenarios.md) defines manual
model-behavior checks for routing, settled requirements, glossary compatibility,
security-fix authority, and the new workflows. The automated suite checks
packaging and real local operations; it does not grade model instruction-following.
