# Agents Grimoire

Agents, skills, souls, and commands for AI coding CLIs, kept in one repository.
`setup.sh` installs them into Gemini CLI, Claude Code, Antigravity, Codex, OpenCode, and Pi.

## What's here

- **Agents** (`agents/`). Subagents, each with its own prompt and tool list. Together
  they form one workflow, and each also works on its own:
  - `strategic-planner` turns a request into a PRD.
  - `technical-architect` turns a PRD into `ARCHITECTURE.md`, ADRs, and a task plan.
  - `forge-master` dispatches tasks from Beads or `plan.md` and sends each result to
    review. It writes no code.
  - `journeyman`, `pragmatic-gopher` (Go), and `vue-artisan` (Vue) implement one task
    test-first and hand back the checks they ran.
  - `paranoid-reviewer` checks that evidence, then approves or rejects. It has no
    file-editing tools.
  - `prose-critic` reviews Markdown drafts for AI writing patterns.
- **Skills** (`skills/`). Instructions a CLI loads into the current session when a task
  matches the skill's description. Some are maintained here and some are vendored from
  other authors. See [Skill sources](#skill-sources).
- **Engineering baseline** ([`instructions/baseline.md`](instructions/baseline.md)).
  Engineering practices that apply under every soul: a design note before code,
  leaving less tech debt than the task found, and reporting checks that ran. Setup
  installs it ahead of the soul, so a soul adds voice and focus on top of it. A
  project's own `AGENTS.md` adds stack conventions and project facts.
- **Souls** (`souls/`). Optional personalities that setup installs as each CLI's global
  instructions: `cipher`, `faolan`, `gilfoyle`, `kernel`, and `trace`.
- **Authority policy** ([`instructions/authority.md`](instructions/authority.md)). The
  skills come from different authors and disagree about when to create files and when
  to stop for the user. This file settles those cases ahead of any skill.
- **Commands** (`commands/`). Slash commands. There is one, `commit`.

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
symlinks that point into this repository and the Claude, Codex, Gemini, OpenCode, and Pi
wrappers that setup generated. It preserves unrelated regular files and symlinks.

### Selecting CLIs

By default every supported CLI found in `PATH` is configured. `--only` and `--skip`
narrow that down, which is useful when one CLI is unavailable or slow:

```bash
./setup.sh --only=claude              # configure Claude Code and nothing else
./setup.sh --only=claude,codex none   # several at once, leaving the soul unchanged
./setup.sh --skip=gemini none         # everything except Gemini
./setup.sh --install-beads none       # explicitly install/update the optional bd CLI
./setup.sh --install-review-tools none # install supported reviewer tools
./setup.sh --install-security-tools none # install the optional Gitleaks scanner
./setup.sh --install-open-code-review none # install optional OCR delegation CLI
./setup.sh --only=pi --with-serena none # configure Pi with Serena
./setup.sh --install-code-intelligence-tools none # install and register both code tools
./setup.sh --install-serena --with-serena none # install and register Serena
./setup.sh --install-codebase-memory --with-codebase-memory none # codebase-memory alone
./setup.sh --install-mempalace --with-mempalace none # install and register MemPalace
```

Valid names are `gemini`, `claude`, `antigravity` (alias `agy`), `codex`, `opencode`, and `pi`.
Both flags take comma-separated lists and cannot be combined.

## What setup installs

| CLI | Soul | Skills | Agents | Commands |
| :--- | :--- | :--- | :--- | :--- |
| Gemini CLI | `~/.gemini/GEMINI.md` | Gemini skill linker | `~/.gemini/agents/` | `~/.gemini/commands/` |
| Claude Code | `~/.claude/CLAUDE.md` | `~/.claude/skills/` | `~/.claude/agents/` | `~/.claude/commands/` |
| Antigravity CLI | `~/.gemini/GEMINI.md`, shared with Gemini | `~/.gemini/antigravity/skills/`, `~/.gemini/antigravity-cli/skills/` | `~/.gemini/antigravity/agents/` | None |
| Codex CLI | `~/.codex/AGENTS.md` | `~/.agents/skills/` | `~/.codex/agents/` | Exposed through skills or plugins |
| OpenCode | `~/.config/opencode/AGENTS.md` | `~/.config/opencode/skills/` | `~/.config/opencode/agents/` | `~/.config/opencode/commands/` |
| Pi | `~/.pi/agent/AGENTS.md` | `~/.pi/agent/skills/` | Requires an extension | `~/.pi/agent/prompts/` |

Source files remain in this repository. Setup links files where the target CLI supports
symlinks and generates target-specific formats where conversion is required.

Activating a soul also writes `~/.agents/AGENTS.md`. That path is the cross-CLI
AGENTS.md convention, not any one CLI's file. Codex reads its own instructions from
`~/.codex/AGENTS.md`, and `~/.agents/skills/` is where Codex finds skills. So setup
writes the shared file whenever a soul is activated, and `--only` and `--skip` never
withhold it. The file is a generated copy of the baseline, the soul, and the authority
policy, like the Codex file. A `none` run regenerates a managed copy and upgrades a
soul link from an earlier version, but it doesn't create the file when it's absent.

When a skill destination is an existing directory or regular file, setup preserves
it and reports that the skill was not linked. The run ends with a warning summary.
To install that skill, move the conflicting path aside and rerun setup.

### Claude Code

Setup generates `~/.claude/CLAUDE.md` with an `@` import for
[`claude/skill-loading.md`](claude/skill-loading.md). Soul activation adds a second import
for the selected soul. The policy asks Claude to select the workflow for the requested
result and load its supporting skills through the native Skill tool. The authority
policy assigns discovery, interviewing, and PRD drafting to separate phases so that
loading another skill does not repeat an interview.

The wrapper also imports the engineering baseline, ahead of the soul, and the
authority policy. Setup appends either import when a managed wrapper from an earlier
version lacks it. `forge-master` passes its subagent rules to every
executor it dispatches.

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
Claude skills with `disable-model-invocation: true` remain manual-only. The
authority policy separately requires the `unslop` writing reference on every task,
including when its command is manual-only. Claude gets the reference from the
hook; other CLIs read the registered skill file when its contents are absent from
context.
For human documentation, the policy also requires reading `technical-writing`
as a reference. Reading either reference does not invoke its command or authorize
extra files.

See Claude Code's documentation for
[`CLAUDE.md` imports](https://code.claude.com/docs/en/memory#import-additional-files),
[skill content lifecycle](https://code.claude.com/docs/en/skills#skill-content-lifecycle),
and [`UserPromptSubmit` hooks](https://code.claude.com/docs/en/hooks#userpromptsubmit).

### Codex

Codex can't import files, so setup generates `~/.codex/AGENTS.md` with copies of the
engineering baseline, the selected soul, and the authority policy, in that order.
Comment lines in the file record the sources. Each `none` run regenerates the copies,
so rerun setup after editing any source.
Setup upgrades a direct soul link from an earlier version, adopts a missing or empty
file, and preserves anything else.

Manual skills set `policy.allow_implicit_invocation: false` in `agents/openai.yaml`.
Codex omits them from automatic skill guidance while keeping explicit `$skill-name`
selection available.

### Pi

Install the [Pi coding agent](https://github.com/earendil-works/pi/tree/main/packages/coding-agent)
separately, then run:

```bash
./setup.sh --only=pi none
./setup.sh --only=pi faolan
```

Setup copies the baseline, soul, and authority policy into `~/.pi/agent/AGENTS.md`, using the
same refresh and preservation rules as Codex. It links skills into Pi's own skills
directory and converts commands into [prompt templates](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/prompt-templates.md),
including `/commit`. Templates ask Pi to run the Git context commands because Pi
does not execute Gemini's `!{command}` substitutions. Arguments use `$ARGUMENTS`.

Set `PI_CODING_AGENT_DIR` to use another agent directory. Setup uses it for instructions,
skills, prompts, and Serena configuration. Run `/reload` in Pi after setup.
Pi core has no subagent loader, so setup skips agent manifests. An extension would
need its own agent format and permissions mapping.

### OpenCode

Setup creates a marker-only `~/.config/opencode/AGENTS.md` when no soul is active.
Having an OpenCode-native global instructions file prevents its Claude Code
compatibility fallback from loading `~/.claude/CLAUDE.md` and exposing Claude-only
imports. Setup adopts a missing or empty regular file, preserves unrelated files and
symlinks, and keeps an existing soul link unchanged on `none`. Selecting a soul replaces
the wrapper with the usual direct link. `disconnect` removes either managed form.

OpenCode loads the engineering baseline and the authority policy through the
`instructions` list in `~/.config/opencode/opencode.json`. Setup adds the paths with Python 3, keeps your other
settings, and backs up the file before changing it. It leaves an `opencode.jsonc` or an
unparseable file alone and prints the path to add yourself.

Support targets current OpenCode 1.x and OpenCode 2. Update an old installation
before investigating compatibility issues. Manual skills use string metadata
`opencode/autoinvoke: "false"` and `opencode/slash: "true"`, alongside
`disable-model-invocation: true`. OpenCode 2 hides them from automatic guidance
and permits explicit selection. Stable 1.19.3 still advertises them automatically
despite those fields. The authority policy tells the agent to wait for invocation,
but this is not native enforcement. Setup adds no permission workaround.

Native omission and explicit activation were verified with OpenCode 2
`0.0.0-beta-19271`, installed as `@opencode-ai/cli` with the `opencode2` executable.
The stable `opencode-ai` package and `opencode` executable remain a separate 1.x
installation. The checks below should be repeated after client upgrades.

This verifies OpenCode 2 skill invocation, not full setup compatibility. The
tested beta loaded project `AGENTS.md` but omitted files from configured
`instructions` lists in captured requests, using both global and project config.
The existing setup helper uses that list for the baseline and the authority policy. Full OpenCode
2 setup support requires resolving this loading gap and checking the other
configuration formats before migration. See the
[OpenCode 2 instruction configuration](https://opencode.ai/v2/docs/instructions#configuration)
for the documented behavior. Setup does not add a workaround for this beta.

### Gemini CLI and Antigravity

Setup links Gemini skills with `gemini skills link`, which asks for security
confirmation. When stdin is not a terminal, no one can answer that prompt, so setup
passes `--consent` instead of waiting. Run setup from a terminal to answer it yourself.

Gemini also reads skills from `~/.agents/skills/`. If a skill is in both places, Gemini
reports a conflict every time it starts. So setup handles Codex first, then links into
Gemini only the skills that `~/.agents/skills/` doesn't already have. It also removes
links that earlier runs left in `~/.gemini/skills/` for skills now found there.
Antigravity setup links skills only into Antigravity's own directories, not into
`~/.gemini/skills/`, because Gemini reads that directory too.

Both CLIs read `~/.gemini/GEMINI.md`, so setup generates one file there with copies of
the baseline, the soul, and the authority policy, the same way it does for Codex. Imports won't work
here. Gemini refuses imports from outside `~/.gemini`, and Antigravity uses a different
import syntax. Setup refreshes the copies when either CLI is configured. Rerun setup
after editing a soul, the baseline, or the policy. The soul belongs to the Gemini row, so a run limited
to Antigravity refreshes the copies but keeps the soul the file already records.
Antigravity truncates a global rule file at 24,000 bytes, and the smoke test keeps
every soul's file under that.

### Agent tool restrictions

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

### Pruning

Cleanup follows `--only` and `--skip` and runs only for installed CLIs selected
by the current setup run.

Setup removes links it previously created that no longer have a source. That covers
links whose target is gone and links left behind by a rename, which still resolve and
would otherwise register one source under two names. Setup considers only symlinks
that point into this repository and never touches regular files or links elsewhere.

Setup doesn't prune generated agent and command files, since it can't tell them apart
from hand-written ones. Delete a retired agent's generated copies yourself. For a
retired Antigravity agent, setup removes its stale instruction link and preserves any
remaining files, including `agent.json`, for manual cleanup.

## Optional tools

### Code intelligence bundle

Install Serena and [codebase-memory](https://github.com/DeusData/codebase-memory-mcp),
then register both for every installed, selected client:

```bash
./setup.sh --install-code-intelligence-tools none
./setup.sh --only=claude,codex --install-code-intelligence-tools none
```

The bundle installs Serena v2.0.0 from its pinned commit in a persistent isolated
`uv` tool environment and codebase-memory v0.12.1 as a native binary. Both
executables are available under `~/.local/bin`. Setup verifies Serena's version
and server command without starting MCP, then registers its local executable.
Both tools install during setup, including on a machine with neither tool present.
The bundle requires Python 3.11 or newer, `uv`, Git, and network access. It does
not require `uvx`. Pi requires native MCP support. `--only` and `--skip` govern
client registration, while installation is shared across clients.

Use codebase-memory for repository architecture, call paths, dependencies, and
change impact. Use Serena for precise symbol lookup, references, and code edits.
Check index freshness and coverage before relying on graph results, then verify
conclusions against source. Both tools support code navigation, so choose the
tool that fits the question instead of querying both for every lookup.

Restart the selected clients after setup. To create the first graph, ask the
agent to index the current repository with codebase-memory. Setup does not start
either server, index a repository, or change codebase-memory's indexing settings.
Ordinary setup continues to install neither tool.

### codebase-memory

Install or register codebase-memory independently:

```bash
./setup.sh --install-codebase-memory none
./setup.sh --with-codebase-memory none
./setup.sh --only=pi --install-codebase-memory --with-codebase-memory none
```

`--install-codebase-memory` installs the pinned v0.12.1 native binary on Linux
and macOS, for x86-64 or ARM64. Linux uses the static portable release. Setup
verifies the archive against a SHA-256 digest recorded in this repository,
checks the staged binary's version, and replaces the executable atomically.
An existing executable remains in place if a download, checksum, or version
check fails. Reruns skip the download when the pinned version is already installed.
macOS also requires its `codesign` command to sign the staged binary.

`--with-codebase-memory` requires the pinned binary in `PATH` unless combined
with `--install-codebase-memory`. It registers the absolute executable path under
the `codebase-memory` MCP server name. No language runtime is needed to run the
native binary. Python 3.11 or newer is needed for Grimoire setup.

Grimoire installs the binary directly instead of running upstream's installer.
It manages selected-client MCP registration without installing upstream guidance,
skills, agent profiles, hooks, or shell startup changes. Add `~/.local/bin` to
your `PATH` to use the CLI in future shells. Existing client entries retain their
launch options and enabled or disabled state, including custom server locations.

Registration uses the same user configuration files as Serena. It preserves
unrelated settings, follows config symlinks, and backs up files before changes.
Invalid JSON or TOML, OpenCode `.jsonc` files, and unsupported nested OpenCode MCP
configuration cause registration to fail without rewriting those files.
`disconnect` removes soul configuration only. To remove codebase-memory from a
client, delete its MCP server entry from that client's configuration.

`python3 tests/code-intelligence-smoke.py` checks installation of both bundled
tools, client selection, installation failures, archive verification,
configuration preservation, and reruns using isolated homes and local release
fixtures. It does not download tools.

### Serena

[Serena](https://oraios.github.io/serena/) provides symbol search, references, and
code editing through MCP. Install it and register its local executable with:

```bash
./setup.sh --install-serena --with-serena none
./setup.sh --only=claude,codex --install-serena --with-serena none
```

`--install-serena` installs the pinned v2.0.0 commit using `uv tool install` and
verifies the resulting `~/.local/bin/serena` executable. It requires Python 3.11
or newer, `uv`, Git, and network access. Used alone, it installs Serena without
registering it. Combined with `--with-serena`, it registers that local executable.
Reruns let `uv` reuse the installed tool environment. Setup never calls Serena's
client setup or initialization commands.

When installing Serena, setup also migrates existing launch commands that use
`uvx` with Grimoire's exact pinned source to the local executable. It preserves
their server options and disabled state. Custom launchers retain their settings.

To register a lazy `uvx` launch command without installing Serena during setup, use:

```bash
./setup.sh --with-serena none
./setup.sh --only=pi --with-serena none
./setup.sh --only=claude,codex --with-serena none
```

Registration alone requires Python 3.11 or newer and `uvx`, supplied by
[uv](https://docs.astral.sh/uv/getting-started/installation/).
Pi also needs a version with [native MCP support](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/mcp.md).
With `--with-serena` alone, setup registers a `uvx` launch command pinned to
Serena v2.0.0's commit. The client downloads and caches Serena and its dependencies
on first use, which requires network access and Git. Language servers may need
[additional dependencies](https://oraios.github.io/serena/01-about/020_programming-languages.html).

| Client | User configuration | Serena context |
| :--- | :--- | :--- |
| Claude Code | `~/.claude.json` | `claude-code` |
| Codex | `$CODEX_HOME/config.toml`, default `~/.codex/config.toml` | `codex` |
| Gemini CLI | `~/.gemini/settings.json` | `ide` |
| Antigravity CLI | `~/.gemini/config/mcp_config.json` | `antigravity` |
| OpenCode | `~/.config/opencode/opencode.json` | `ide` |
| Pi | `~/.pi/agent/mcp.json`, or under `PI_CODING_AGENT_DIR` | `ide` |

Setup disables [Serena usage reporting](https://oraios.github.io/serena/02-usage/050_configuration.html#usage-reporting)
with `SERENA_USAGE_REPORTING=false` in the server's environment. Reruns add this opt-out
to existing local Serena entries, preserving their other environment values, launch
options, and disabled state. OpenCode uses its `environment` field. Setup also adds
`--enable-web-dashboard false` to disable the web dashboard entirely. Reruns update
existing dashboard flags to keep it disabled. Setup refuses remote
Serena entries because their reporting policy must be configured on the remote server.

Setup preserves other settings, backs up files before changes, and avoids duplicate
entries on reruns. Invalid JSON or TOML and OpenCode configurations with a `.jsonc` file
cause Serena setup to fail without rewriting those files. Update such configurations manually.

The launch command uses `--project-from-cwd` so Serena selects the client's current
project. Antigravity uses explicit project activation instead. Ask the agent to
activate your project if it was not selected automatically, then read Serena's initial
instructions. See [Serena's client setup](https://oraios.github.io/serena/02-usage/030_clients.html)
and [Antigravity's MCP configuration](https://antigravity.google/docs/mcp).

Restart your client after configuration and check its MCP server list. For Pi, run
`pi mcp list` or use `/mcp`. `disconnect` removes soul configuration only. To remove
Serena, delete its server entry from the relevant client configuration.

### MemPalace

[MemPalace](https://github.com/MemPalace/mempalace) provides searchable memory
through a local MCP server. Install the pinned package and enable it for the
installed, selected clients:

```bash
./setup.sh --install-mempalace --with-mempalace none
./setup.sh --only=claude --install-mempalace --with-mempalace none
```

The flags are independent. `--install-mempalace` installs
[`mempalace==3.11.0`](https://pypi.org/project/mempalace/3.11.0/) from PyPI in an
isolated uv tool environment, with executables in `~/.local/bin`. It requires
`uv` and Python 3.11 or newer, uses that interpreter without downloading another
Python, and skips installation when the expected CLI and server already exist.
Setup reports when the directory needs to be added to `PATH`.

`--with-mempalace` requires Python 3.11 or newer and the tested MemPalace 3.11.0
CLI and `mempalace-mcp` in `PATH`, or the combined installation above. It registers
an absolute executable path with `--transport stdio`. It uses the same six user
configuration locations listed under Serena, respects `--only` and `--skip`,
and honors `CLAUDE_CONFIG_DIR`, `CODEX_HOME`, and `PI_CODING_AGENT_DIR`.
Pi requires native MCP support.
The OpenCode entry uses the supported 1.x configuration format; the OpenCode 2
setup limitations described above still apply. An existing OpenCode 2
`mcp.servers` layout is preserved and requires manual configuration.

For Claude Code and Codex, `--with-mempalace` also installs auto-save hooks and
imports existing transcripts. Claude imports `<claude-profile>/projects`.
Codex imports `<codex-profile>/sessions` and `<codex-profile>/archived_sessions`.
The profiles default to `~/.claude` and `~/.codex`, respectively. The Claude-only
example above leaves Codex and OpenCode configuration and history untouched.
Selection does not remove earlier registrations or memories from other clients.

Setup merges hooks into Claude's `settings.json` or Codex's `hooks.json`,
preserving personal hooks and the existing `unslop` hook. Auto-save runs on
`Stop`, `PreCompact`, and `SessionEnd`. Stop and SessionEnd saves run in the
background. **In Codex, review and trust the installed hooks through `/hooks`
before auto-save can run.** See the [Codex hooks documentation](https://learn.chatgpt.com/docs/hooks).
Gemini, Antigravity, OpenCode, and Pi receive MCP registration only. Setup reports
that automatic capture is unavailable and imports none of their history.

Imports use MemPalace's conversation importer, leave source files unchanged,
and can create the memory store and download an embedding model on first use.
MemPalace skips unchanged transcripts on repeat imports and tracks progress so
you can rerun setup after a failed import. No separate `mempalace init` is needed
for this transcript workflow. Project ingestion remains a separate choice.
Memory stays in the configured MemPalace store, outside this repository.
Beads and project documents keep their existing responsibilities.

Setup preserves existing MemPalace entries and disabled state. For Claude and
Codex capture, local `mempalace-mcp` entries can supply `--palace`, `--backend`,
and environment values. Disabled entries skip hooks and import. Custom commands,
remote connections, or unsupported arguments cause capture setup to stop with
an explanation, preserving the registration. New entries disable Chroma telemetry.
Setup backs up changed files and preserves unrelated settings and symlinks.
Reruns add no duplicate entries or managed hooks. Invalid JSON or TOML and
OpenCode `.jsonc` configurations require manual configuration.

Restart the configured client and check its MCP server list. Auto-save failures
record a generic status in
`${XDG_STATE_HOME:-~/.local/state}/agents-grimoire/mempalace/capture.log` without
transcript content. Rerun setup to retry history imports. `disconnect` leaves
MemPalace configuration in place. To disconnect it, remove its MCP entry and
the hooks marked `# agents-grimoire: mempalace` from that client's settings.

`python3 tests/mempalace-smoke.py` checks installation, configuration, capture,
selection, and repeat imports in isolated homes without network access.
For an installed MemPalace 3.11.0 runtime, run the additional storage checks:

```bash
python3 tests/mempalace-native.py --bin-dir ~/.local/bin
```

These checks use synthetic transcripts, temporary SQLite storage, and a local
fake embedding endpoint. They do not read your history or download a model.

MemPalace 3.11.0 was also exercised through real uv installation, repeat setup,
and MCP `initialize` and `tools/list` calls in an isolated home. Codex and Claude
recognized the generated registrations, and OpenCode 1.x connected to the server.
Codex also recognized all three generated hooks and required explicit trust.
Gemini, Antigravity, and Pi have configuration-fixture coverage, without live
client verification. These checks do not assess memory retrieval quality.

### Beads

The `strand-weaver` skill can coordinate work in any project that uses
[Beads](https://github.com/gastownhall/beads). This repository provides the
machine-level tooling: setup links Strand Weaver into every selected harness,
and the optional flag below installs the shared `bd` executable once for the
machine. It does not turn this repository into a Beads project.

Install or update the CLI explicitly with:

```bash
./setup.sh --install-beads none
```

Setup disables Beads usage metrics with `bd metrics off` for an existing compatible
installation and after an explicit install or update. It also sets
`BD_DISABLE_METRICS=true` during setup so installation hooks and capability checks
do not report usage. If saving the opt-out fails, setup stops with an error.

You can instead install Beads separately using an upstream-supported method.
On activation, Strand Weaver verifies `bd version` and `bd where`, then uses
`bd prime` for instructions that match the installed version. If the current
project has no active Beads workspace, ordinary work continues without Beads.
For work likely to span sessions, split into dependent or parallel workstreams,
or require a durable audit trail, Strand Weaver asks once whether you want to
adopt Beads. Declining or not answering defaults to continuing without it, and
the skill does not repeatedly prompt during the same session.

Without Beads, `technical-architect` can write the task plan to `plan.md`, and
`forge-master` dispatches from that file instead.

For a target project you intend to adopt, review the side effects before
authorizing Strand Weaver to run `bd init --non-interactive --quiet`: current
Beads can create `.beads/`, update agent instructions, install hooks, and create
a git commit in that target project. The globally linked Strand Weaver skill is the shared
integration for Claude Code, Codex, Gemini, Antigravity, OpenCode, and Pi; this
setup does not run Beads' separate `bd setup <harness>` recipes in this or other
projects. Those upstream integrations are optional and outside this repository's
machine-provisioning contract. Neither the skill nor setup treats a configured
git or Dolt remote as permission to push.

### Reviewer tools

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

### Security tools

Install the optional secret scanner explicitly:

```bash
./setup.sh --install-security-tools none
```

This option requires Python 3.8 or newer. It downloads the official Gitleaks
8.30.1 archive for Linux or macOS on x64 or ARM64, verifies its pinned SHA-256
checksum, and installs the executable into `~/.local/bin`. It checks the downloaded
executable's version before replacing an existing installation and reports when
the directory needs to be added to `PATH`. A repeat run keeps the pinned version
without downloading it again. Other platforms require a separate installation.

Normal setup does not install Gitleaks. The flag is independent of
`--install-review-tools`; combine them to install both toolsets. Semgrep, Bandit,
and `govulncheck` remain under the existing review-tool option. Reviews prefer a
project's existing scanner, and the skills do not install tools during an audit.
This option installs the scanner without running scans or adding hooks or CI.

The installer is [security/install-gitleaks.py](security/install-gitleaks.py).
Its pinned checksums come from the
[official 8.30.1 release](https://github.com/gitleaks/gitleaks/releases/tag/v8.30.1).
`python3 tests/security-tools-smoke.py` checks download failures, checksum and
executable verification, supported platforms, upgrades, and repeat runs without
network access. The setup smoke test checks flag routing and failure reporting.

### Open Code Review delegation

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
project-local OCR configuration. It does link the global review rules below.

#### Global review rules

OCR checks rules in this order and uses the first match: `--rule`, the project's
`.opencodereview/rule.json`, the global `~/.opencodereview/rule.json`, then its
built-in rules. The built-in rule for every `.ts`, `.js`, `.tsx`, `.jsx`, `.mjs`, and
`.cjs` file includes React and DOM checks, even in server code.
[`open-code-review/`](open-code-review/) has a global `rule.json` that replaces it:

- `rules/ts_js.md` covers the same file types. It keeps OCR's framework-neutral
  checks and drops the React and DOM ones.
- `rules/vue.md` covers Vue 3 single-file components. OCR has no built-in Vue rule,
  so `.vue` files otherwise get its generic rule.

Both rules open with the precision-over-recall instruction from OCR's Python and
Go rules. Python files keep OCR's built-in rule, which has no framework checks.

Both entries set `"merge_system_rule": false`, so the global rules never pull in
OCR's built-in rule.

When setup detects a compatible OCR, it links `rule.json` and `rules/` into
`~/.opencodereview`. OCR resolves the rule file paths relative to that directory.
If either path already exists as a real file or directory, setup preserves it, links
neither, and prints a warning. To use these rules, move your own `rule.json` aside
and rerun setup.

Put browser or server guidance in each project's `.opencodereview/rule.json`. A
project rule that matches a file replaces the global rule for it. With
`"merge_system_rule": true`, OCR adds its built-in rule, React checks included, not
the global one. Set it only for paths where you want OCR's built-in rule, such as
`**/*.{tsx,jsx}` in a React project.

`rules/ts_js.md` is adapted from OCR's `ts_js_tsx_jsx.md`, and the opening
instruction in both rules from its `python.md`, under the
[Apache License 2.0](licenses/open-code-review.txt).

## Skill sources

### Project-owned skills

`agent-handoff`, `strand-weaver`, and `incremental-implementation` are maintained
in this repository rather than updated through Git subtrees.

Two pilot adaptations are also maintained here: `create-verification-skill`
from Lauren Tan and `deprecation-and-migration` from Addy Osmani. Their source
revisions and frozen update entries are recorded in `subtrees.cfg`. The verification
generator uses the project's local skill convention and keeps prerequisite fixes
within the requested scope. The migration skill checks mixed-version writers and
distinguishes application rollback from data recovery.

The local [incremental-implementation skill](skills/incremental-implementation/SKILL.md)
replaces the former Addy Osmani import with self-contained guidance for staged work.
Its design draws on Addy's [incremental delivery](https://github.com/addyosmani/agent-skills/blob/main/skills/incremental-implementation/SKILL.md),
Matt Pocock's [behavior-focused testing](https://github.com/mattpocock/skills/blob/main/skills/engineering/tdd/SKILL.md),
ECC's [contract verification](https://github.com/affaan-m/ECC/blob/5064474d4d762dc9640234a41617cccb79185cec/skills/contract-first/SKILL.md),
and pstack's [runtime evidence](https://github.com/cursor/plugins/blob/main/pstack/skills/blast-radius/SKILL.md).
These are design references, not required companion skills.

### Vendored skills and updates

The following collections have MIT notices outside their imported skill directories.
Those notices are retained separately because subtree extraction omits them.

| Source | Included skills | Retained notice |
| :--- | :--- | :--- |
| [Matt Pocock](https://github.com/mattpocock/skills) | `tdd`, `diagnosing-bugs`, `improve-codebase-architecture`, `codebase-design`, `domain-modeling`, `grilling`, `retro`, `writing-for-agents` | [MIT, Matt Pocock](licenses/mattpocock-skills.txt) |
| [pstack, Lauren Tan](https://github.com/cursor/plugins/tree/main/pstack) | `technical-writing`, `unslop`, `blast-radius`, `create-verification-skill` | [MIT, Lauren Tan](licenses/pstack.txt) |
| [ECC](https://github.com/affaan-m/ECC) | `api-design`, `deployment-patterns` | [MIT, Affaan Mustafa](licenses/ECC.txt) |
| [Addy Osmani](https://github.com/addyosmani/agent-skills) | `idea-refine`, `deprecation-and-migration` | [MIT, Addy Osmani](licenses/addyosmani-agent-skills.txt) |
| [GitHub](https://github.com/github/awesome-copilot) | `prd`, `security-review` | [MIT, GitHub](licenses/github-awesome-copilot.txt) |

The complete import catalog, including other sources, is
[subtrees.cfg](.devops/scripts/subtrees.cfg). Its entries specify upstream paths
and update exceptions. Tracked workflow bodies and supporting references,
including ECC's two skill files, stay unmodified. The six manual skills carry
local client invocation metadata in their frontmatter and Codex sidecars.
Preserve those metadata overlays when updating from upstream.
The frozen `blast-radius`, `create-verification-skill`,
`deprecation-and-migration`, `idea-refine`, `security-review`, and
`security-best-practices` entries are locally maintained adaptations. Other
conflicts are settled by the authority policy or agent prompts.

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

For security reviews, `security-best-practices` covers Python,
JavaScript/TypeScript, and Go. The adapted `security-review` covers Java, PHP,
Ruby, and Rust. Mixed-language reviews use both where relevant and return one
report. General debugging does not activate either workflow. The adaptation is
based on GitHub's
[`613efc8`](https://github.com/github/awesome-copilot/commit/613efc8c21d9b3ce642dff361d17006cd9967e28).
It replaces the static vulnerable-package watchlist and version-specific report
examples with current advisory evidence. Language patterns are investigation
leads that need a verified exploit path. Reviews propose fixes, while requests
to fix findings authorize the scoped changes and verification.

Both security workflows use the same
[secret-scanning guidance](skills/security-best-practices/references/secret-scanning.md).
They prefer the project's deterministic scanner, then investigate candidates and
runtime disclosure paths. The optional Gitleaks runner emits finding locations
without credential values or source excerpts. It distinguishes findings from
failures and records the scan scope, scanner version, configuration, baseline,
and coverage limits. It does not install scanners or change hooks, allowlists,
or baselines. Gitleaks remains optional for setup and the skill collection;
`setup.sh --install-security-tools none` installs it only when requested.

`security-best-practices` retains its upstream language references and adds the
shared scanner reference and runner locally. Its reviewed source is
[`49f948f`](https://github.com/openai/skills/commit/49f948faa9258a0c61caceaf225e179651397431).
The import is frozen so upstream updates receive review alongside this addition.
`python3 tests/secret-scanner-smoke.py` checks the runner's output boundary and
failure handling. When Gitleaks is installed, it also runs disposable filesystem
and Git-history fixtures. Set `GITLEAKS_BIN=/path/to/gitleaks` to select a test
binary. Without it, the real scanner checks are reported as skipped. The runner
was verified with Gitleaks 8.30.1. These tests do not establish model behavior.

The six Matt imports were reviewed together at
[`5beb35b`](https://github.com/mattpocock/skills/commit/5beb35b040e3de97e54fa9e386d7e42d15c295c2).
They use `GLOSSARY.md` for new domain glossaries. The authority policy preserves
existing projects' `CONTEXT.md` and `CONTEXT-MAP.md` conventions without creating
duplicate glossaries or renaming project files. The pstack writing pair was reviewed
at [`88d4751`](https://github.com/cursor/plugins/commit/88d47514b82e7c44f00f2b2a72ff6dd12158038c).

`retro` is a manual retrospective on the current or named coding session. It
returns proposed environment improvements without changing instructions or filing
issues. Its `writing-for-agents` dependency covers instruction structure and skill
discovery; `technical-writing` covers human documentation, and `unslop` reviews prose.

The new `retro` and `writing-for-agents` imports are pinned snapshots with
supporting files. `retro` also carries local invocation metadata. They have no
subtree ancestry yet and use `skip_update`. Refresh them by reviewing and copying
the complete upstream directory. Preserve local invocation metadata, then update
the pinned ref in `subtrees.cfg`. Creating subtree ancestry would require separate
Git commits; setup does not create those commits.

The pilot verification output is packaged under
[`tests/fixtures/verify-grimoire`](tests/fixtures/verify-grimoire/SKILL.md).
`python3 tests/skill-pilot-smoke.py` copies it into a disposable project's local
skill directory, drives the real setup script in an isolated home, and checks
that evidence survives cleanup. Pi's discovery executable is a stub, so this
does not prove that a live Pi runtime loads the installed instructions.

The same command runs a SQLite migration pilot with separate old and new
consumers. It demonstrates stale data from an unsynchronized old writer,
compatible writes through a backfill and read cutover, a destructive contract
step, and recovery from a backup. It does not establish production lock behavior,
concurrent transaction safety, or live rollout readiness.

[`tests/skill-scenarios.md`](tests/skill-scenarios.md) defines manual model-behavior
checks for routing, settled requirements, glossary compatibility, security-fix
authority, and the new workflows. The automated suite checks packaging and real
local operations; it does not grade model instruction-following.

The manual skills are `blast-radius`, `create-verification-skill`,
`improve-codebase-architecture`, `retro`, `technical-writing`, and `unslop`.
`python3 tests/skill-contract-smoke.py` checks their Claude, Codex, and OpenCode
metadata alignment. To check installed clients' native behavior, run:

```bash
python3 tests/skill-invocation-native.py
# Or select one installed client:
python3 tests/skill-invocation-native.py --client opencode2
```

These opt-in checks use temporary homes and projects with a localhost provider
that rejects inference. They check automatic omission, an automatic control skill,
and explicit expansion of all six skill bodies. The Claude check also verifies
that the standing `unslop` hook works, then removes the fixture hook before
checking explicit commands. The OpenCode 2 fixture supplies the authority policy
through project `AGENTS.md`; it does not establish global setup compatibility.
The checks require installed clients and permission to bind localhost sockets.
They do not use account credentials, call a model, or prove
that a model follows the instructions. Verified versions were Codex 0.163.0,
Claude Code 2.1.304, and OpenCode 2 `0.0.0-beta-19271`.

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

## Agents, skills, and souls

A skill is a set of instructions that the CLI adds to the current session when a task
matches the skill's description. It shares the session's context and tools. Write one
for a technique that should apply wherever it's relevant, such as `tdd` or
`api-design`. A skill is still a prompt, so the model can skip or misapply a step.
Tests and review catch that. The skill alone doesn't.

An agent runs in its own context with its own prompt and tool list, and returns a
summary when it finishes. Write one for a role: work that needs a fresh context,
different tool permissions, or a handoff to another agent. `paranoid-reviewer` is an
agent so that it can review without file-editing tools.

A soul sets the voice and stance, following the
[OpenClaw soul pattern](https://docs.openclaw.ai/concepts/soul). Agents set what gets
done. Keeping them apart lets you swap an agent's role and keep its personality, or
use one soul across several agents.

## Structure

```bash
agents-grimoire/
├── agents/        # Agent definitions
├── claude/        # Claude-only instructions imported by the generated wrapper
├── commands/      # Slash commands
├── docs/          # Background research
├── instructions/  # Cross-CLI rules: the engineering baseline and the authority policy
├── licenses/      # Notices for vendored skills and adapted rules
├── mcp/           # Optional Serena and MemPalace config installers
├── open-code-review/  # Global Open Code Review rules
├── opencode/      # OpenCode config installer
├── skills/        # Skills, one directory each with a SKILL.md
├── souls/         # Personalities installed as global instructions
├── tests/         # Setup and skill contract tests
└── .devops/       # Subtree import catalog and update script
```

[`docs/building-modular-agentic-software-development.md`](docs/building-modular-agentic-software-development.md)
is the research report behind the role-based agent design.

## Testing

Verify the installer and Strand Weaver's static and live Beads contracts with:

```bash
./tests/verify.sh
```

Verification requires Python 3.11 or newer. To check Pi and Serena setup separately:

```bash
python3 tests/pi-serena-smoke.py
python3 tests/code-intelligence-smoke.py
```

The live ledger checks run in an isolated temporary git repository and are
skipped when the optional `bd` CLI is not installed. Installer coverage uses a
temporary home directory and never performs a package installation.
