# 🧙 Agents Grimoire

> *A living collection of agent knowledge, capabilities, and command systems.*

Agents Grimoire is a centralized repository for building, organizing, and evolving AI CLI agents.
It serves as a modular system for managing:

* Agent configurations
* Skills and capabilities
* Slash commands and workflows
* Extensions and integrations

## 🔮 Philosophy

This repository treats AI agents as **composable systems**, not one-off prompts.

Each agent is:

* **Defined** (clear role and behavior)
* **Equipped** (skills and tools)
* **Extended** (commands and integrations)

The goal is to create reusable, portable, and scalable agent workflows.

## 📂 Structure

```bash
agents-grimoire/
├── agents/        # Core agent definitions (personas, system prompts)
├── skills/        # Reusable capabilities (tasks, behaviors)
├── commands/      # Slash commands and CLI workflows
├── extensions/    # External integrations and tooling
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

* **Agents** → `agent-<role>`
* **Skills** → `skill-<capability>`
* **Commands** → `/action-name`
* **Extensions** → `ext-<integration>`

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

