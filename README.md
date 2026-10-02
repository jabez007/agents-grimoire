# 🧙 Agents Grimoire

> *A living collection of agent knowledge, capabilities, and command systems.*

Agents Grimoire is a centralized repository for building, organizing, and evolving AI CLI agents.
It serves as a modular system for managing:

* Agent configurations
* Skills and capabilities
* Slash commands and workflows
* Extensions and integrations

## Installation

Run the setup script and select a soul, continue without changing the current soul,
or disconnect existing configuration for this repository's souls:

```bash
./setup.sh
```

You can also provide the choice non-interactively:

```bash
./setup.sh faolan
./setup.sh none
./setup.sh disconnect
```

`none` leaves existing soul configuration unchanged. `disconnect` removes soul
symlinks that point into this repository and the Claude, Codex, and OpenCode wrappers
that setup generated. It preserves unrelated regular files and symlinks.

### Selecting CLIs

By default every supported CLI found in `PATH` is configured. `--only` and `--skip`
narrow that down, which is useful when one CLI is unavailable or slow:

```bash
./setup.sh --only=claude              # configure Claude Code and nothing else
./setup.sh --only=claude,codex none   # several at once, leaving the soul unchanged
./setup.sh --skip=gemini none         # everything except Gemini
./setup.sh --install-beads none       # explicitly install/update the optional bd CLI
./setup.sh --install-review-tools none # install supported reviewer tools
./setup.sh --install-open-code-review none # install optional OCR delegation CLI
```

Valid names are `gemini`, `claude`, `antigravity` (alias `agy`), `codex` and `opencode`.
Both flags take comma-separated lists and cannot be combined.

### Optional Beads integration

The `strand-weaver` skill can coordinate work in any project that uses
[Beads](https://github.com/gastownhall/beads). This repository provides the
machine-level tooling: setup links Strand Weaver into every selected harness,
and the optional flag below installs the shared `bd` executable once for the
machine. It does not turn this repository into a Beads project.

Install or update the CLI explicitly with:

```bash
./setup.sh --install-beads none
```

You can instead install Beads separately using an upstream-supported method.
On activation, Strand Weaver verifies `bd version` and `bd where`, then uses
`bd prime` for instructions that match the installed version. If the current
project has no active Beads workspace, ordinary work continues without Beads.
For work likely to span sessions, split into dependent or parallel workstreams,
or require a durable audit trail, Strand Weaver asks once whether you want to
adopt Beads. Declining or not answering defaults to continuing without it, and
the skill does not repeatedly prompt during the same session.

For a target project you intend to adopt, review the side effects before
authorizing Strand Weaver to run `bd init --non-interactive --quiet`: current
Beads can create `.beads/`, update agent instructions, install hooks, and create
a git commit in that target project. The globally linked Strand Weaver skill is the shared
integration for Claude Code, Codex, Gemini, Antigravity, and OpenCode; this
setup does not run Beads' separate `bd setup <harness>` recipes in this or other
projects. Those upstream integrations are optional and outside this repository's
machine-provisioning contract. Neither the skill nor setup treats a configured
git or Dolt remote as permission to push.

### Optional reviewer tools

The `paranoid-reviewer` agent prefers checks already configured by each project.
It does not download tools during a review, and a missing optional tool is reported
as a coverage gap rather than a defect.

For a shared fallback toolset, install the supported tools explicitly:

```bash
./setup.sh --install-review-tools none
```

This option requires [uv](https://docs.astral.sh/uv/), npm, Node.js >= 14, and Git >= 2.41.
It installs pinned versions
of Semgrep, Ruff, and Bandit in isolated uv environments, with their commands in
`~/.local/bin`. When Go is available, it also installs a pinned `govulncheck` there.
It also installs Open Code Review globally through npm for delegated review with
the agent's existing model. The script verifies each installed command and tells
you if `~/.local/bin` is not currently in `PATH`.

The option does not install ESLint or golangci-lint. ESLint belongs in each
JavaScript project's dependencies so its version and plugins match that project.
Install golangci-lint through its official binary or platform package-manager
method; its maintainers do not recommend source installation. Project-owned tool
versions and commands take precedence over this shared fallback toolset.

### Optional Open Code Review delegation

The `paranoid-reviewer` agent can use [Open Code Review](https://github.com/alibaba/open-code-review)
to select changed files and resolve matching review rules. In
[delegation mode](https://github.com/alibaba/open-code-review/blob/v1.12.9/pages/src/content/docs/en/integrations/delegate.md),
the agent performs the review with its existing model. No OCR API key or provider
configuration is required.

`--install-review-tools` includes the pinned OCR release. To install OCR alone, use:

```bash
./setup.sh --install-open-code-review none
```

This option requires npm, Node.js >= 14, and Git >= 2.41. It installs
`@alibaba-group/open-code-review@1.12.9` globally and verifies that `ocr` resolves
to Open Code Review and supports `delegate preview` and `delegate rule`.
Keep npm's global bin directory in `PATH`. Both flags can be combined with
`--install-beads`. Passing both reviewer flags installs OCR once.
Ordinary setup detects an existing OCR installation without installing packages.

The reviewer uses `ocr delegate preview` for the requested Git scope, then
`ocr delegate rule` for the selected paths. It checks exclusions and performs
the semantic analysis itself. Project checks and the existing review phases
still run. Missing or failed OCR commands are reported as coverage gaps.
Setup does not configure providers, install upstream agent plugins, or create
project-local OCR configuration.

### Project-owned skills

`agent-handoff`, `strand-weaver`, and `incremental-implementation` are maintained
in this repository rather than updated through Git subtrees.

The local [incremental-implementation skill](skills/incremental-implementation/SKILL.md)
replaces the former Addy Osmani import with self-contained guidance for staged work.
Its design draws on Addy's [incremental delivery](https://github.com/addyosmani/agent-skills/blob/main/skills/incremental-implementation/SKILL.md),
Matt Pocock's [behavior-focused testing](https://github.com/mattpocock/skills/blob/main/skills/engineering/tdd/SKILL.md),
ECC's [contract verification](https://github.com/affaan-m/ECC/blob/5064474d4d762dc9640234a41617cccb79185cec/skills/contract-first/SKILL.md),
and pstack's [runtime evidence](https://github.com/cursor/plugins/blob/main/pstack/skills/blast-radius/SKILL.md).
These are design references, not required companion skills.

### Vendored skill sources and updates

The following collections have MIT notices outside their imported skill directories.
Those notices are retained separately because subtree extraction omits them.

| Source | Included skills | Retained notice |
| :--- | :--- | :--- |
| [Matt Pocock](https://github.com/mattpocock/skills) | `tdd`, `diagnosing-bugs`, `improve-codebase-architecture`, `codebase-design`, `domain-modeling`, `grilling` | [MIT, Matt Pocock](licenses/mattpocock-skills.txt) |
| [pstack, Lauren Tan](https://github.com/cursor/plugins/tree/main/pstack) | `technical-writing`, `unslop`, `blast-radius` | [MIT, Lauren Tan](licenses/pstack.txt) |
| [ECC](https://github.com/affaan-m/ECC) | `api-design`, `deployment-patterns` | [MIT, Affaan Mustafa](licenses/ECC.txt) |

The complete import catalog, including other sources, is
[subtrees.cfg](.devops/scripts/subtrees.cfg). Its entries specify upstream paths
and update exceptions. ECC's two skill files are kept unmodified.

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

`blast-radius` is frozen with `skip_update` because its local copy removes
references to pstack skills that are not included here. Review upstream changes
and reconcile those references before clearing the flag.

Updates create local subtree commits. Review the imported changes and run
`./tests/verify.sh` before pushing. `--no-gc` preserves unrelated unreachable Git objects.
Recheck the upstream license notices when updating; these separately retained
copies are not refreshed by the subtree script.

### Pruning

Cleanup follows `--only` and `--skip` and runs only for installed CLIs selected
by the current setup run. Antigravity also uses the shared Gemini skill path.

Setup removes links it previously created that no longer have a source — both links
whose target is gone and links left behind by a rename, which still resolve and would
otherwise register one source under two names. Only symlinks pointing into this
repository are considered; regular files and links elsewhere are never touched.
Generated agent and command files are not pruned, since they cannot be distinguished
from hand-written ones.
For a retired Antigravity agent, setup removes its stale instruction link and
preserves any remaining files, including `agent.json`, for manual cleanup.

The script detects installed CLIs and configures each supported target:

| CLI | Soul | Skills | Agents | Commands |
| :--- | :--- | :--- | :--- | :--- |
| Gemini CLI | `~/.gemini/GEMINI.md` | Gemini skill linker | `~/.gemini/agents/` | `~/.gemini/commands/` |
| Claude Code | `~/.claude/CLAUDE.md` | `~/.claude/skills/` | `~/.claude/agents/` | `~/.claude/commands/` |
| Antigravity CLI | — | `~/.gemini/antigravity/skills/`, `~/.gemini/antigravity-cli/skills/` | `~/.gemini/antigravity/agents/` | — |
| Codex CLI | `~/.codex/AGENTS.md` | `~/.agents/skills/` | `~/.codex/agents/` | Exposed through skills or plugins |
| OpenCode | `~/.config/opencode/AGENTS.md` | `~/.config/opencode/skills/` | `~/.config/opencode/agents/` | `~/.config/opencode/commands/` |

Activating a soul also links it to `~/.agents/AGENTS.md`. That path is the cross-CLI
AGENTS.md convention rather than any one CLI's file — Codex reads its own instructions
from `~/.codex/AGENTS.md`, and `~/.agents/skills/` is where Codex finds skills — so it
is written whenever a soul is activated, and `--only` / `--skip` never withhold it.

Setup links Gemini skills with `gemini skills link`, which asks for security
confirmation. When stdin is not a terminal, no one can answer that prompt, so setup
passes `--consent` instead of waiting. Run setup from a terminal to answer it yourself.

Gemini also reads skills from `~/.agents/skills/`. If a skill is in both places, Gemini
reports a conflict every time it starts. So setup handles Codex first, then links into
Gemini only the skills that `~/.agents/skills/` doesn't already have. It also removes
links that earlier runs left in `~/.gemini/skills/` for skills now found there.
Antigravity setup links skills only into Antigravity's own directories, not into
`~/.gemini/skills/`, because Gemini reads that directory too.

Source files remain in this repository. Setup links files where the target CLI supports
symlinks and generates target-specific formats where conversion is required.

Agent manifests list Gemini CLI tool names under `tools`. For Claude Code and OpenCode,
setup denies the native equivalent of each mapped tool that a manifest leaves out.
Claude agents get `disallowedTools`, and OpenCode agents get `permission` entries set
to `deny`. For example, `paranoid-reviewer` lists no file-writing tools, so Claude
denies it `Edit`, `Write`, and `NotebookEdit`, and OpenCode denies `edit`. The mapping
is a denylist, so MCP tools and native tools with no Gemini counterpart stay available.
A manifest without a `tools` list gets no restrictions. Shell access is mapped as a
whole, so an agent granted `run_shell_command` can still change files through the shell.

Codex agents are generated without restrictions. Their only control is
`sandbox_mode`, which governs shell commands as well as file edits. A read-only
sandbox would block the Beads and worktree commands `forge-master` runs and the
project checks `paranoid-reviewer` runs. Antigravity's generated `agent.json`
carries no tool fields either.

When a skill destination is an existing directory or regular file, setup preserves
it and reports that the skill was not linked. The run ends with a warning summary.
To install that skill, move the conflicting path aside and rerun setup.

For OpenCode, setup creates a marker-only `~/.config/opencode/AGENTS.md` when no soul
is active. Having an OpenCode-native global instructions file prevents its Claude Code
compatibility fallback from loading `~/.claude/CLAUDE.md` and exposing Claude-only
imports. Setup adopts a missing or empty regular file, preserves unrelated files and
symlinks, and keeps an existing soul link unchanged on `none`. Selecting a soul replaces
the wrapper with the usual direct link. `disconnect` removes either managed form.

For Claude Code, setup generates `~/.claude/CLAUDE.md` with an `@` import for
[`claude/skill-loading.md`](claude/skill-loading.md). Soul activation adds a second import
for the selected soul. The policy asks Claude to invoke all applicable skills through
its native Skill tool and apply them together throughout the task.

The wrapper also imports [`instructions/authority.md`](instructions/authority.md). The
skills here disagree about when to create files and when to stop for the user, and that
file settles those cases ahead of any skill. Setup appends the import to a managed
wrapper from an earlier version. `forge-master` passes its subagent rules to every
executor it dispatches.

OpenCode loads the same file through the `instructions` list in
`~/.config/opencode/opencode.json`. Setup adds the path with Python 3, keeps your other
settings, and backs up the file before changing it. It leaves an `opencode.jsonc` or an
unparseable file alone and prints the path to add yourself.

Codex can't import files, so setup generates `~/.codex/AGENTS.md` with copies of the
selected soul and the authority policy. Comment lines in the file record both sources.
Each `none` run regenerates the copies, so rerun setup after editing either source.
Setup upgrades a direct soul link from an earlier version, adopts a missing or empty
file, and preserves anything else. Gemini CLI and Antigravity don't load the policy yet.

Claude setup requires Python 3. It merges a `UserPromptSubmit` command hook into
`~/.claude/settings.json`. The hook reads this checkout's `skills/unslop/SKILL.md`
on every prompt, so edits to that file take effect on the next prompt. This supplies
the complete writing rules without relying on Claude to fetch them. The policy also
requires Claude to review drafted text before sending it or passing it to a write tool.
Supplying instructions does not guarantee that Claude follows every rule.

Setup preserves other settings and hooks, backs up settings before changes, and
avoids duplicate hooks on reruns. It replaces only command hooks with the suffix
`# agents-grimoire: unslop`. Invalid settings cause setup to fail without rewriting
the settings file. `--only` and `--skip` control hook installation along with the
other Claude configuration. `disconnect` removes soul configuration only, so the
unslop hook remains installed. To remove it, delete the marked command hook from
`~/.claude/settings.json`.

If an unrelated regular file already occupies `~/.claude/CLAUDE.md`, setup adopts
it only when it is empty. Setup preserves non-empty regular files and unrelated
symlinks, then prints the policy import to add manually. Replace any condensed
unslop guidance in personal instructions with that import so the hook supplies the
current rules. Start a new Claude session after setup to load the changed instructions.
Skills with `disable-model-invocation: true` remain manual-only.

See Claude Code's documentation for
[`CLAUDE.md` imports](https://code.claude.com/docs/en/memory#import-additional-files),
[skill content lifecycle](https://code.claude.com/docs/en/skills#skill-content-lifecycle),
and [`UserPromptSubmit` hooks](https://code.claude.com/docs/en/hooks#userpromptsubmit).

## 🔮 Philosophy

This repository treats AI agents as **composable systems**, not one-off prompts.

Each agent is:

* **Defined** (clear role and behavior)
* **Equipped** (skills and tools)
* **Extended** (commands and integrations)

The goal is to create reusable, portable, and scalable agent workflows.

## 🧠 Agents vs. Skills: The Practical Guide

This guide clarifies the architectural and operational differences between **Agents** and **Skills** in modern agentic CLI tools like **Gemini CLI**, **Claude Code**, **Codex CLI**, and **OpenCode**.

### 1. Core Distinction: "The Brain" vs. "The Hands"

The most important distinction is how each component interacts with the user and the system's reasoning process.

| Feature | **Agent (The Brain)** | **Skill (The Hands)** |
| :--- | :--- | :--- |
| **Logic Type** | **Adaptive Reasoning.** Uses judgment to adjust its plan if it hits an obstacle. | **Functional Logic.** A deterministic, "if-this-then-that" repeatable workflow. |
| **Goal Persistence** | **High.** Once given a goal, it works autonomously until the objective is met. | **None.** It executes a specific task reactively and then stops. |
| **Role** | **The Orchestrator.** It decides which tools (Skills) to use and when. | **The Capability.** It *is* the tool in the shed waiting to be used. |
| **Context** | **Isolated.** Operates in its own context loop; returns only a summary to save tokens. | **Shared.** Specialized instructions are injected directly into the active session. |
| **Mental Model** | **Hire a Contractor.** You delegate a large goal and wait for the result. | **Give a Playbook.** You teach your assistant a specific technique. |

### 2. When to Build an Agent (or Sub-Agent)

Build an **Agent** when the task requires high-level strategy, multi-step execution, or a specific role.

*   **Adaptive Problem Solving:** If the task might require "Plan B" or "Plan C" (e.g., "Fix this bug, even if the first three things you try fail").
*   **Goal-Driven Autonomy:** If you want to say "Refactor the Auth module" and walk away while it decomposes that into 20 sub-tasks.
*   **Context Isolation:** Use an agent for high-output tasks (like mass refactors) to prevent the "thinking process" from bloating your main chat history.

**File Location:** Defined as `.md` files in `agents/`.

### 3. When to Build a Skill

Build a **Skill** when the task is a specific functional capability or a "how-to" guide that should be applied consistently.

*   **Deterministic Execution:** If the task should happen the same way every time (e.g., "Sort these imports," "Format this JSON").
*   **Reactive Capabilities:** If you want the AI to "know how to do X" automatically the moment it sees a specific file or error.
*   **Modular Tools:** Think of Skills as the "bricks" that the Agent uses to build the "house."

**File Location:** Defined as a directory in `skills/` containing a `SKILL.md` file.

### 4. Summary Decision Matrix

| If your goal is to... | Build a... |
| :--- | :--- |
| **Orchestrate a strategy** | **Agent** |
| **Provide a functional tool** | **Skill** |
| **Handle multi-step "Plan B" tasks** | **Agent** |
| **Enforce a fixed standard** | **Skill** |
| **Isolate a massive refactor** | **Agent** |
| **Automate a frequent reactive fix** | **Skill** |

---

## 🎭 Agents vs. Souls: The OpenClaw Pattern

Drawing from the [OpenClaw guidelines](https://docs.openclaw.ai/concepts/soul), this repository separates an agent's **operating rules** from its **personality**.

*   **Souls (`souls/*.md`):** Define the **Voice & Stance** (How the agent talks). This is the personality, the boundaries, and the underlying philosophy (e.g., "Be genuinely helpful, not performatively helpful"). It prevents the agent from sounding like a bland corporate drone.
*   **Agents (`agents/*.md`):** Define the **Operating Rules** (What the agent does). This is the "brain"—the strategic role, the tools it uses, and the specific workflows it executes (e.g., "When asked to refactor, follow these steps").

By separating the two, you can swap out an agent's role while keeping its personality, or apply the same underlying "Soul" to multiple specialized Agents.

---

## 📂 Structure

```bash
agents-grimoire/
├── agents/        # Core agent definitions (personas, specialist roles)
├── claude/        # Claude-only instructions imported by the generated wrapper
├── instructions/  # Cross-CLI rules, such as the authority policy
├── opencode/      # OpenCode config installer
├── skills/        # Reusable capabilities (tasks, behaviors)
├── commands/      # Slash commands and CLI workflows
├── extensions/    # External integrations and tooling
├── souls/         # Openclaw style SOUL.md files (personalities, system prompts)
├── templates/     # Scaffolds for new agents or skills
└── docs/          # Usage, patterns, and conventions
```

## 🧪 Usage

Agents and components in this repo are designed to be:

* Composable across different AI tools (CLI, APIs, local agents)
* Easily version-controlled and iterated
* Portable between environments

Verify the installer and Strand Weaver's static and live Beads contracts with:

```bash
./tests/verify.sh
```

The live ledger checks run in an isolated temporary git repository and are
skipped when the optional `bd` CLI is not installed. Installer coverage uses a
temporary home directory and never performs a package installation.

## 🧠 Design Principles

* **Modularity over monoliths**
* **Explicit over implicit behavior**
* **Reusable over one-off prompts**
* **Version everything**

## 📜 Naming Conventions

To keep things consistent:

* **Agents** → `<role>`
* **Skills** → `<capability>`
* **Commands** → `/action-name`
* **Extensions** → `<integration>`

## 🛠️ Future Ideas

* Agent orchestration patterns
* Shared memory layers
* Semantic skill discovery
* CLI tooling for dynamic loading

---

## ⚡ Optional Flavor Layer 

To sprinkle in just a *touch* of theme:

* Agents = *“constructs”* (optional)
* Skills = *“invocations”*
* Commands = *“runes”*

But keep this subtle — think:

> 90% engineering, 10% mystique
