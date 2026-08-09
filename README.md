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
or disconnect existing links to this repository's souls:

```bash
./setup.sh
```

You can also provide the choice non-interactively:

```bash
./setup.sh faolan
./setup.sh none
./setup.sh disconnect
```

`none` leaves existing soul configuration unchanged. `disconnect` removes only soul
symlinks that point into this repository; regular files and unrelated symlinks are preserved.

### Selecting CLIs

By default every supported CLI found in `PATH` is configured. `--only` and `--skip`
narrow that down, which is useful when one CLI is unavailable or slow:

```bash
./setup.sh --only=claude              # configure Claude Code and nothing else
./setup.sh --only=claude,codex none   # several at once, leaving the soul unchanged
./setup.sh --skip=gemini none         # everything except Gemini
```

Valid names are `gemini`, `claude`, `antigravity` (alias `agy`), `codex` and `opencode`.
Both flags take comma-separated lists and cannot be combined.

### Pruning

Setup removes links it previously created that no longer have a source — both links
whose target is gone and links left behind by a rename, which still resolve and would
otherwise register one source under two names. Only symlinks pointing into this
repository are considered; regular files and links elsewhere are never touched.
Generated agent and command files are not pruned, since they cannot be distinguished
from hand-written ones.

The script detects installed CLIs and configures each supported target:

| CLI | Soul | Skills | Agents | Commands |
| :--- | :--- | :--- | :--- | :--- |
| Gemini CLI | `~/.gemini/GEMINI.md` | Gemini skill linker | `~/.gemini/agents/` | `~/.gemini/commands/` |
| Claude Code | `~/.claude/CLAUDE.md` | `~/.claude/skills/` | `~/.claude/agents/` | `~/.claude/commands/` |
| Antigravity CLI | — | Gemini/Antigravity skill paths | `~/.gemini/antigravity/agents/` | — |
| Codex CLI | `~/.codex/AGENTS.md` | `~/.agents/skills/` | `~/.codex/agents/` | Exposed through skills or plugins |
| OpenCode | `~/.config/opencode/AGENTS.md` | `~/.config/opencode/skills/` | `~/.config/opencode/agents/` | `~/.config/opencode/commands/` |

Activating a soul also links it to `~/.agents/AGENTS.md`. That path is the cross-CLI
AGENTS.md convention rather than any one CLI's file — Codex reads its own instructions
from `~/.codex/AGENTS.md`, and `~/.agents/skills/` is where Codex finds skills — so it
is written whenever a soul is activated, and `--only` / `--skip` never withhold it.

Source files remain in this repository. Setup links files where the target CLI supports
symlinks and generates target-specific formats where conversion is required.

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
