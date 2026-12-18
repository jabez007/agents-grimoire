# Agents Grimoire

Agents, skills, souls, and commands for AI coding CLIs, kept in one repository.
`setup.sh` installs them into Claude Code, Antigravity, Codex, OpenCode, Pi, and Pi Poly
Agent.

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
- **[Souls](#choosing-a-soul)** (`souls/`). Optional personalities that setup installs
  as global instructions for the selected CLIs.
- **Authority policy** ([`instructions/authority.md`](instructions/authority.md)). The
  skills come from different authors and disagree about when to create files and when
  to stop for the user. This file settles those cases ahead of any skill.
- **Commands** (`commands/`). Slash commands. There is one, `commit`. CLIs without
  custom commands get each one as a skill that only the user can start.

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

[`docs/building-modular-agentic-software-development.md`](docs/building-modular-agentic-software-development.md)
is the research report behind the role-based agent design.

### Choosing a soul

Use the name in the first column with `./setup.sh`. A soul changes what the
agent pays attention to. Its tools and permissions stay the same.

| Setup name | What the soul pays attention to |
| --- | --- |
| [`cipher`](souls/cipher.md) | Which security risks are plausible and which controls reduce them. |
| [`elara`](souls/elara.md) | Past decisions and unfinished work worth revisiting as circumstances change. |
| [`faolan`](souls/faolan.md) | Who a decision affects, what each person wants to protect, and what a small experiment could settle. |
| [`gilfoyle`](souls/gilfoyle.md) | Which defects block approval and whether safeguards justify their cost. |
| [`kernel`](souls/kernel.md) | How components interact and how the next engineer will diagnose a failure. |
| [`trace`](souls/trace.md) | What public records support and how to reduce privacy risks. |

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

Without a terminal on stdin, setup never prompts and leaves the soul unchanged.
Setup checks every prerequisite and settles the soul before it installs or writes
anything, so a missing tool stops the run before it changes your configuration.
That includes finding none of the selected CLIs in `PATH`. A `disconnect` run is
the exception: it still removes the files setup manages, then reports the missing
CLIs.

`none` leaves existing soul configuration unchanged. `disconnect` removes the
instruction files setup manages: soul symlinks that point into this repository, the
Claude, Codex, Antigravity, OpenCode, Pi, and Poly wrappers that setup generated, and
`~/.agents/AGENTS.md`. The Claude, Codex, Antigravity, Pi, and Poly wrappers also carry the
engineering baseline and authority policy, so those go too. Rerun setup with
`none` to restore them without a soul. `disconnect` preserves unrelated regular
files and symlinks, and leaves hooks and MCP registrations in place.

### Selecting CLIs

By default every supported CLI found in `PATH` is configured. `--only` and `--skip`
narrow that down, which is useful when one CLI is unavailable or slow:

```bash
./setup.sh --only=claude              # configure Claude Code and nothing else
./setup.sh --only=claude,codex none   # several at once, leaving the soul unchanged
./setup.sh --skip=opencode none       # everything except OpenCode
```

Valid names are `claude`, `antigravity` (alias `agy`), `codex`, `opencode`, `pi`, and `poly`
for [Pi Poly Agent](#pi-poly-agent).
Both flags take comma-separated lists and cannot be combined. The
[optional tools](#optional-tools) add their own flags.

## What setup installs

| CLI | Soul | Skills | Agents | Commands |
| :--- | :--- | :--- | :--- | :--- |
| Claude Code | `~/.claude/CLAUDE.md` | `~/.claude/skills/` | `~/.claude/agents/` | `~/.claude/commands/` |
| Antigravity CLI | `~/.gemini/config/AGENTS.md` | `~/.agents/skills/` | `~/.gemini/config/agents/` | `~/.gemini/antigravity-cli/skills/`, as skills |
| Codex CLI | `~/.codex/AGENTS.md` | `~/.agents/skills/` | `~/.codex/agents/` | `~/.codex/skills/`, as skills |
| OpenCode | `~/.config/opencode/AGENTS.md` | `~/.agents/skills/` | `~/.config/opencode/agents/` | `~/.config/opencode/commands/` |
| Pi | `~/.pi/agent/AGENTS.md` | `~/.agents/skills/` | Requires an extension | `~/.pi/agent/prompts/` |
| Pi Poly Agent | `~/.poly/agent/AGENTS.md` | `~/.agents/skills/` | Requires an extension | `~/.poly/agent/prompts/` |

Source files remain in this repository. Setup links files where the target CLI supports
symlinks and generates target-specific formats where conversion is required.

Codex, Antigravity, OpenCode, and Pi all read skills from `~/.agents/skills/`, so setup
links each skill there once when any of them is selected and installed. Pi reads that
folder even when `PI_CODING_AGENT_DIR` points elsewhere, as it does under Poly. Claude
Code reads only `~/.claude/skills/`, so it gets its own links. OpenCode also reads
`~/.claude/skills/` and keeps one copy of each skill, preferring `~/.agents/skills/`.
Earlier versions also linked skills into `~/.gemini/antigravity/skills/`,
`~/.gemini/antigravity-cli/skills/`, `~/.config/opencode/skills/`, and Pi's
`skills/` folder. A run for that CLI removes the links there that point at this
repository's skills, once `~/.agents/skills/` links the same skill, and keeps
everything else.

`agy` lists skills from `~/.agents/skills/` starting with version 1.5.16. For an
earlier `agy`, setup keeps linking skills into `~/.gemini/antigravity-cli/skills/`.

Codex and the Antigravity CLI have no custom commands, so setup writes each command as
a skill that only the user can start. Codex starts it with `$commit`, and `agy` lists
it under `/skills`. The skill sets `disable-model-invocation` and Codex's
`allow_implicit_invocation: false`, so neither model starts it unasked. Setup writes
these skills into `~/.codex/skills/` and `~/.gemini/antigravity-cli/skills/`, which
only those CLIs read, and not into `~/.agents/skills/`, where OpenCode and Pi would
list `/commit` twice. The skill asks the model to run the Git commands that the
command runs before the model sees the prompt. A same-named skill without setup's
marker comment is kept.

Whenever Codex is selected and installed, setup sets its global permission default
to **Approve for me** in `$CODEX_HOME/config.toml`, defaulting to
`~/.codex/config.toml`. No option flag is needed. Every run enforces these values,
including when the file already has different values:

```toml
approval_policy = "on-request"
approvals_reviewer = "auto_review"
sandbox_mode = "workspace-write"
```

Codex setup requires Python 3.11 or newer. The update preserves unrelated settings,
follows config symlinks, and backs up existing files before changes. Reruns leave an
already-correct file untouched. Restart Codex and start a new session to use the
defaults. [Auto-review](https://learn.chatgpt.com/docs/sandboxing/auto-review)
reviews eligible approval requests while the workspace sandbox stays in place.

Activating a soul writes every soul file in the table for the CLIs that `--only` and
`--skip` select, whether or not that CLI is installed. It also writes
`~/.agents/AGENTS.md`. That path is the cross-CLI AGENTS.md convention, not any one
CLI's file. Codex reads its own instructions from `~/.codex/AGENTS.md`, and
`~/.agents/skills/` is where Codex finds skills. So setup writes the shared file
whenever a soul is activated, and `--only` and `--skip` never withhold it. The file is
a generated copy of the baseline, the soul, and the authority policy, like the Codex
file. A `none` run regenerates a managed copy and upgrades a soul link from an earlier
version, but it doesn't create the file when it's absent.

Setup replaces an instructions file only when it manages that file: a wrapper setup
generated, a link to one of this repository's souls, or a missing or empty regular
file. Any other file or symlink holds your own instructions. Setup preserves it,
prints the soul or policy paths to add yourself, and ends with a warning summary
that counts the files it didn't replace. This applies to soul activation and to
`none` runs. A `none` run doesn't warn about a personal OpenCode `AGENTS.md`,
because OpenCode loads the baseline and authority policy from `opencode.json`.
To let setup manage a file, move it aside and rerun setup.

Skills follow the same rule. When a skill destination is an existing directory or
regular file, setup preserves it and reports that the skill was not linked. To install
that skill, move the conflicting path aside and rerun setup.

### Claude Code

Setup generates `~/.claude/CLAUDE.md` with `@` imports for the engineering
baseline, the selected soul, [`claude/skill-loading.md`](claude/skill-loading.md),
and the authority policy, in that order. The skill-loading policy asks Claude to
select the workflow for the requested result and load its supporting skills through
the native Skill tool. The authority policy assigns discovery, interviewing, and PRD
drafting to separate phases so that loading another skill does not repeat an
interview. `forge-master` passes its subagent rules to every executor it dispatches.

When a managed wrapper from an earlier version lacks the baseline or authority
import, a `none` run adds it in place and keeps any lines you added. The baseline
goes ahead of the soul and the authority policy goes last.

Claude setup requires Python 3. It merges a `UserPromptSubmit` command hook into
`~/.claude/settings.json`. The hook prints this checkout's `skills/unslop/SKILL.md`,
then `claude/prompt-reminders.md`, on every prompt, so edits to either file take
effect on the next prompt. This supplies the complete writing rules, and the code
navigation reminder Claude otherwise skips, without relying on Claude to fetch
them. The policy also requires Claude to review drafted text before sending it or
passing it to a write tool. Supplying instructions does not guarantee that Claude
follows every rule.

Setup preserves other settings and hooks, backs up settings before changes, and
avoids duplicate hooks on reruns. It replaces only command hooks with the suffix
`# agents-grimoire: unslop`, a name kept from when the hook printed only unslop.
Invalid settings cause setup to fail without rewriting the settings file. `--only`
and `--skip` control hook installation along with the other Claude configuration.
`disconnect` leaves the prompt hook installed. To remove it, delete the marked
command hook from `~/.claude/settings.json`.

Keep personal Claude rules in `~/.claude/rules/`. Claude Code loads every
Markdown file there in every project, and setup never changes that directory, so
your rules and the managed `CLAUDE.md` load side by side. Leave out rules the
engineering baseline already covers.

If your own instructions already occupy `~/.claude/CLAUDE.md`, setup preserves the
file and prints the imports to add. To switch, move your rules into
`~/.claude/rules/`, move `CLAUDE.md` aside, and rerun setup. Replace any condensed
unslop guidance in personal instructions with the skill-loading import so the hook
supplies the current rules. Start a new Claude session after setup to load the
changed instructions. See Claude Code's documentation for
[user-level rules](https://code.claude.com/docs/en/memory#user-level-rules).

Claude skills with `disable-model-invocation: true` remain manual-only. The
authority policy separately requires the `unslop` writing reference on every task,
including when its command is manual-only. Claude Code, Codex, and Antigravity get
the reference from a prompt hook. OpenCode and Pi read the registered skill file when
its contents are absent from context. For human documentation, the policy also requires reading
`technical-writing` as a reference. Reading either reference does not invoke its
command or authorize extra files.

See Claude Code's documentation for
[`CLAUDE.md` imports](https://code.claude.com/docs/en/memory#import-additional-files),
[skill content lifecycle](https://code.claude.com/docs/en/skills#skill-content-lifecycle),
and [`UserPromptSubmit` hooks](https://code.claude.com/docs/en/hooks#userpromptsubmit).

### Codex

Codex can't import files, so setup generates `~/.codex/AGENTS.md` with copies of the
engineering baseline, the selected soul, and the authority policy, in that order.
Comment lines in the file record the sources. Each `none` run regenerates the copies,
so rerun setup after editing any source. Setup upgrades a direct soul link from an
earlier version and adopts a missing or empty file. It preserves any other file,
including during soul activation.

Manual skills set `policy.allow_implicit_invocation: false` in `agents/openai.yaml`.
Codex omits them from automatic skill guidance while keeping explicit `$skill-name`
selection available.

Setup merges a `UserPromptSubmit` hook into `~/.codex/hooks.json` that prints this
checkout's `skills/unslop/SKILL.md` on every prompt. Codex adds the output to the
prompt as developer context. It uses the installer and the
`# agents-grimoire: unslop` marker that Claude's hook uses, with the same
preservation rules. Codex leaves out `claude/prompt-reminders.md`, which names a
Claude tool. **Codex runs a new or changed hook only after you trust it with
`/hooks`.** Codex limits hook context to about 2,500 tokens by default and replaces
longer output with a preview. `SKILL.md` is about 5,900 bytes, well under that. See
the [Codex hooks documentation](https://learn.chatgpt.com/docs/hooks).

### Pi

Install the [Pi coding agent](https://github.com/earendil-works/pi/tree/main/packages/coding-agent)
separately, then run:

```bash
./setup.sh --only=pi none
./setup.sh --only=pi faolan
```

Setup copies the baseline, soul, and authority policy into `~/.pi/agent/AGENTS.md`, using the
same refresh and preservation rules as Codex. It converts commands into [prompt templates](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/prompt-templates.md),
including `/commit`. Templates ask Pi to run the Git context commands because Pi
does not execute the `!{command}` substitutions in the command source. Arguments use
`$ARGUMENTS`.

Set `PI_CODING_AGENT_DIR` to use another agent directory. Setup uses it for instructions,
skills, prompts, and MCP configuration. Run `/reload` in Pi after setup.
Pi core has no subagent loader, so setup skips agent manifests. An extension would
need its own agent format and permissions mapping.

### Pi Poly Agent

[Pi Poly Agent](https://github.com/jabez007/pi-poly-agent) runs its own pinned Pi
with a separate agent folder, its profile. Setup configures that profile as the
`poly` client, with the same files and rules as Pi:

```bash
./setup.sh --only=poly none
```

The profile is `PI_POLY_PROFILE`, or `~/.poly/agent` when the variable is unset,
the same choice Poly makes. Like Poly, setup does not expand a tilde in the
variable. It reads a relative path from the folder you run setup in, after
following any links in that folder's path, as Poly does. It resolves `..` in the
variable from the path text, so `link/../profile` is the `profile`
folder beside `link`, wherever `link` points. Setup treats Poly as installed when `poly` is in `PATH`
or the profile folder exists, which covers Poly run from a checkout. A soul
activation writes Poly's `AGENTS.md` only then, so machines without Poly get no
`~/.poly` folder. When setup creates the profile, only your user can read it, as
when Poly creates it. That holds when Pi's folder is the profile and Pi's files
come first. If the profile already lets other users in, setup removes their access
and says so. It leaves the mode of the folder above the profile alone. Poly refuses
a profile with a link anywhere in its path, except at or above your home folder for
the default profile. Setup warns about such a profile and writes nothing there for
Poly. Pi accepts links, so when Pi's folder is that profile, setup still writes Pi's
files but leaves the folder's permissions alone.

Optional MCP servers go into the profile's `mcp.json`. Poly refuses to start with
an `mcp.json` it hasn't been told to trust, so review the file and run
`poly launch --trust-native-resources` once. Without a `poly` command, start Poly
once with `--trust-native-resources` however you usually launch it. If you set
`PI_POLY_PROFILE` for setup, set it for that launch too, or Poly trusts its default
profile instead. Setup's hint shows the command with the absolute profile path. Setup skips Pi's MCP version check for
Poly, because Poly pins its own Pi.

### OpenCode

Setup creates a marker-only `~/.config/opencode/AGENTS.md` when no soul is active.
Having an OpenCode-native global instructions file prevents its Claude Code
compatibility fallback from loading `~/.claude/CLAUDE.md` and exposing Claude-only
imports. Setup adopts a missing or empty regular file, preserves unrelated files and
symlinks, and keeps an existing soul link unchanged on `none`. Selecting a soul replaces
the marker file with a direct link to the soul. `disconnect` removes either managed form.

OpenCode loads the engineering baseline and the authority policy through the
`instructions` list in `~/.config/opencode/opencode.json`. Setup adds the paths with
Python 3, keeps your other settings, and backs up the file before changing it. It
leaves an `opencode.jsonc` or an unparseable file alone and prints the paths to add
yourself.

Setup supports OpenCode 1.x and OpenCode 2.5.1 or newer. OpenCode 2 reads the 1.x
configuration that setup writes, including the `instructions` list and MCP entries, and loads the
generated agents and commands. Update an old installation before investigating
compatibility issues. See [Maintaining](docs/maintaining.md#opencode-2) for the
verified versions.

Manual skills use string metadata `opencode/autoinvoke: "false"` and
`opencode/slash: "true"`, alongside `disable-model-invocation: true`. OpenCode 2
hides them from automatic guidance and permits explicit selection. OpenCode 1.19.3
still advertises them automatically despite those fields. The authority policy tells
the agent to wait for invocation, but this is not native enforcement. Setup adds no
permission workaround.

### Antigravity

Setup generates `~/.gemini/config/AGENTS.md` for Antigravity with copies of the
baseline, the soul, and the authority policy, the same way it does for Codex, because
Antigravity's import syntax differs from Claude's. Rerun setup after editing a soul,
the baseline, or the policy. Antigravity truncates a global rule file at 24,000 bytes,
and the smoke test keeps every soul's file under that.

Earlier versions wrote that file to `~/.gemini/GEMINI.md` for Antigravity and Gemini
CLI. Antigravity reads `~/.gemini/GEMINI.md` as well as its own file, so it would
load the policies twice. When Antigravity is selected, setup removes a `GEMINI.md` it
generated and keeps one you wrote. A run without a soul argument moves the soul that
file recorded to the new file. Setup removes the old file only once Antigravity's file
is setup's and loads, or on disconnect. While your own `~/.gemini/config/AGENTS.md`
is in the way, setup keeps `GEMINI.md` and warns.

Antigravity has no per-prompt hook event. Setup writes a `PreInvocation` hook named
`agents-grimoire-unslop` into `~/.gemini/config/hooks.json` and leaves every other
named hook there alone. Antigravity runs `PreInvocation` before every model call, so
`shared/antigravity-prompt-hook.py` injects `skills/unslop/SKILL.md` as a system
message on a turn's first call and nothing on later calls. Edits to the skill take
effect on the next turn. To remove the hook, delete that entry. MemPalace can't
parse Antigravity transcripts yet, so setup installs no MemPalace capture hook for
Antigravity.

### Agent tool restrictions

Agent manifests say what an agent may do under `capabilities`, in terms no single CLI
owns. Every agent can read files. The other capabilities are:

| Capability | Grants | Claude Code | OpenCode | Antigravity |
| :--- | :--- | :--- | :--- | :--- |
| `shell` | Running commands | `Bash` | `bash` | `run_command`, `command_status` |
| `edit` | Changing existing files | `Edit`, `NotebookEdit` | `edit` | `edit_file` |
| `write` | Creating files | `Write` | `edit` | `write_file` |
| `web` | Web search and fetch | `WebSearch`, `WebFetch` | `websearch`, `webfetch` | `search_web`, `read_url_content` |
| `skills` | Loading skills | `Skill` | `skill` | None needed |
| `delegate` | Starting subagents | `Agent` | `task` | `invoke_subagent`, `manage_subagents` |
| `ask` | Asking the user | `AskUserQuestion` | `question` | `ask_question` |

For Claude Code and OpenCode, setup denies the native tools of each capability a
manifest leaves out. Claude agents get `disallowedTools`, and OpenCode agents get
`permission` entries set to `deny`. For example, `paranoid-reviewer` has neither `edit`
nor `write`, so Claude denies it `Edit`, `Write`, and `NotebookEdit`, and OpenCode
denies `edit`. The mapping is a denylist, so MCP tools and native tools outside the
table stay available. A manifest without a `capabilities` list gets no restrictions.
Shell access is mapped as a whole, so an agent granted `shell` can still change files
through the shell.

Codex agents are generated without restrictions. Their only control is
`sandbox_mode`, which governs shell commands as well as file edits. A read-only
sandbox would block the Beads and worktree commands `forge-master` runs and the
project checks `paranoid-reviewer` runs.

Antigravity's `tools` list works the other way: it allows only the tools it names.
Setup lists `read_file`, `list_dir`, `grep_search`, and `find_by_name` for every agent,
then the Antigravity tools of each capability the manifest grants. Antigravity agents
read skill files directly, so `skills` adds no tool. Antigravity won't start an agent
whose list names a tool it doesn't know, or two names for the same tool, such as
`view_file` and `read_file`. Every name in the table starts under `agy` 1.2.14.

### Pruning

Cleanup follows `--only` and `--skip` and runs only for installed CLIs selected
by the current setup run.

Setup removes links it previously created that no longer have a source. That covers
links whose target is gone and links left behind by a rename, which still resolve and
would otherwise register one source under two names. Setup considers only symlinks
that point into this repository and never touches regular files or links elsewhere.

Setup also generates agent and command files for each CLI, and each one carries a
marker comment naming its source in `agents/` or `commands/`. Command skills for
Codex and Antigravity have it in the body, and Codex agents on their first line as a
TOML comment. The other agents and commands, and the Pi and Poly prompts, have it as
a YAML comment inside the frontmatter, which the CLI doesn't send to the model.
While the source exists, every run overwrites the file. Setup writes a new file and
renames it into place, so it never writes through a symlink. A symlink at one of
these paths is yours, and setup leaves it and the file it points to. In a Poly
profile, as for Antigravity agents and command skills, setup replaces only a file
that has its marker. That includes Pi's folder when it is the Poly profile, as
Poly's launcher sets it. Earlier versions wrote the other files without one, so there
setup also replaces a same-named file without it. Once the source is gone,
setup removes a file that still has the marker and keeps files without it, so delete
the marker line from a retired agent or command you want to keep. Agent files from
before the marker existed are removed when their name and description match an agent
this repository retired. Setup's own links point into this checkout, so a folder
reached through a link below your home folder is yours, perhaps another checkout's.
That holds when a later `..` in the path leaves the link. There setup lists each
retired file, marked or not, as kept and leaves it for you to delete.

Earlier versions copied the agent manifests into `~/.gemini/agents` for Gemini CLI.
Antigravity reads that directory too, and it won't start an agent whose manifest names
a tool it doesn't know, which every Gemini manifest did. Setup no longer installs
agents there. An Antigravity run deletes each file there that matches a committed
version of its manifest byte for byte, or a retired agent's, and keeps files you
edited. When `~/.gemini/agents` or a folder above it below your home folder is a link,
or leads to this checkout, setup deletes nothing there.

Setup no longer configures Gemini CLI, and `--only` and `--skip` reject the name.
Earlier runs linked skills into `~/.gemini/skills/` and commands into
`~/.gemini/commands/`, and registered MCP servers in `~/.gemini/settings.json`. Setup
leaves those in place. Delete them yourself if you no longer use Gemini CLI.

Earlier versions also wrote each Antigravity agent as
`~/.gemini/antigravity/agents/<name>/agent.json` with a link to its manifest. The
Antigravity CLI doesn't read that layout. An Antigravity run removes those links, and
removes an `agent.json` that matches the one setup wrote for the current manifest or
for a retired agent. It keeps other files, including an `agent.json` you edited, and
names the folder for manual cleanup.

## Optional tools

Ordinary setup installs none of these. Each flag below authorizes one install, and
can be combined with the others and with `--only` or `--skip`:

```bash
./setup.sh --install-beads none                    # install or update the bd CLI
./setup.sh --install-review-tools none             # install supported reviewer tools
./setup.sh --install-security-tools none           # install the Gitleaks scanner
./setup.sh --install-open-code-review none         # install the OCR delegation CLI
./setup.sh --install-code-intelligence-tools none  # install and register Serena and codebase-memory
./setup.sh --install-serena --with-serena none     # install and register Serena alone
./setup.sh --install-codebase-memory --with-codebase-memory none # codebase-memory alone
./setup.sh --install-mempalace --with-mempalace none # install and register MemPalace
./setup.sh --install-tokeneconomizer --with-tokeneconomizer none # install and register TokenEconomizer
```

The MCP registrations below use these user configuration files:

| Client | User configuration | Serena context |
| :--- | :--- | :--- |
| Claude Code | `~/.claude.json` | `claude-code` |
| Codex | `$CODEX_HOME/config.toml`, default `~/.codex/config.toml` | `codex` |
| Antigravity CLI | `~/.gemini/config/mcp_config.json` | `antigravity` |
| OpenCode | `~/.config/opencode/opencode.json` | `ide` |
| Pi | `~/.pi/agent/mcp.json`, or under `PI_CODING_AGENT_DIR` | `ide` |
| Pi Poly Agent | `~/.poly/agent/mcp.json`, or under `PI_POLY_PROFILE` | `ide` |

Registration preserves unrelated settings, follows config symlinks, backs up files
before changes, and adds no duplicate entries on reruns. Invalid JSON or TOML,
OpenCode `.jsonc` files, and unsupported nested OpenCode MCP configuration cause
registration to fail without rewriting those files. Pi needs a version with
[native MCP support](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/mcp.md).
`disconnect` leaves MCP registrations in place. To remove a server from a client,
delete its entry from that client's configuration. Restart the selected clients
after setup and check their MCP server lists. For Pi, run `pi mcp list` or use `/mcp`.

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
The bundle requires Python 3.11 or newer, `uv`, Git, and network access. It does
not require `uvx`. `--only` and `--skip` govern client registration, while
installation is shared across clients.

Use codebase-memory for repository architecture, call paths, dependencies, and
change impact. Use Serena for precise symbol lookup, references, and code edits.
Check index freshness and coverage before relying on graph results, then verify
conclusions against source. Both tools support code navigation, so choose the
tool that fits the question instead of querying both for every lookup.

To create the first graph, ask the agent to index the current repository with
codebase-memory. Setup does not start either server, index a repository, or change
codebase-memory's indexing settings.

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
the `codebase-memory` MCP server name. The native binary needs no language
runtime, but both flags need Python 3.11 or newer to run setup's installer and
configuration helpers.

Grimoire installs the binary directly instead of running upstream's installer.
It manages selected-client MCP registration without installing upstream guidance,
skills, agent profiles, hooks, or shell startup changes. Add `~/.local/bin` to
your `PATH` to use the CLI in future shells. Existing client entries retain their
launch options and enabled or disabled state, including custom server locations.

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
With `--with-serena` alone, setup registers a `uvx` launch command pinned to
Serena v2.0.0's commit. The client downloads and caches Serena and its dependencies
on first use, which requires network access and Git. Language servers may need
[additional dependencies](https://oraios.github.io/serena/01-about/020_programming-languages.html).

Setup disables [Serena usage reporting](https://oraios.github.io/serena/02-usage/050_configuration.html#usage-reporting)
with `SERENA_USAGE_REPORTING=false` in the server's environment. Reruns add this opt-out
to existing local Serena entries, preserving their other environment values, launch
options, and disabled state. OpenCode uses its `environment` field. Setup also adds
`--enable-web-dashboard false` to disable the web dashboard entirely. Reruns update
existing dashboard flags to keep it disabled. Setup refuses remote
Serena entries because their reporting policy must be configured on the remote server.

The launch command uses `--project-from-cwd` so Serena selects the client's current
project. Antigravity uses explicit project activation instead. Ask the agent to
activate your project if it was not selected automatically, then read Serena's initial
instructions. See [Serena's client setup](https://oraios.github.io/serena/02-usage/030_clients.html)
and [Antigravity's MCP configuration](https://antigravity.google/docs/mcp).

### MemPalace

[MemPalace](https://github.com/MemPalace/mempalace) provides searchable memory
through a local MCP server. Install the pinned package and enable it for the
installed, selected clients:

```bash
./setup.sh --install-mempalace --with-mempalace none
./setup.sh --only=claude --install-mempalace --with-mempalace none
```

The flags are independent. `--install-mempalace` installs the temporary local
build `mempalace==3.12.0+grimoire.1` in an isolated uv tool environment, with
executables in `~/.local/bin`. The builder verifies the official
[3.12.0 wheel](https://pypi.org/project/mempalace/3.12.0/) against a pinned SHA-256
and backports Codex conversation parsing from
[PR #2233](https://github.com/MemPalace/mempalace/pull/2233). The backport reads
`item_completed` events first and falls back to the upstream parser for legacy
and `response_item`-only rollouts. Original source paths are preserved.
The wheel and its base are cached in
`${XDG_CACHE_HOME:-~/.cache}/agents-grimoire/mempalace`.
It requires
`uv` and Python 3.11 or newer, uses that interpreter without downloading another
Python, and skips installation when the expected CLI and server already exist.
Setup reports when the directory needs to be added to `PATH`.

`--with-mempalace` requires Python 3.11 or newer and MemPalace 3.12.0+grimoire.1
CLI and `mempalace-mcp` in `PATH`, or the combined installation above. It registers
an absolute executable path with `--transport stdio`. The entry sets
`MEMPALACE_MCP_IDLE_HOURS=0`, because MemPalace otherwise exits after 8 idle hours
and clients do not restart it. Setup preserves an existing entry, so add that
variable by hand to entries an earlier setup wrote. It respects `--only` and
`--skip`, and honors `CLAUDE_CONFIG_DIR`, `CODEX_HOME`, and `PI_CODING_AGENT_DIR`.
The OpenCode entry uses the 1.x configuration format, which OpenCode 2 also reads.
An existing OpenCode 2 `mcp.servers` layout is preserved and requires manual
configuration.

For Claude Code and Codex, `--with-mempalace` also installs auto-save hooks and
imports existing transcripts. Claude imports `<claude-profile>/projects`.
Codex imports `<codex-profile>/sessions` and `<codex-profile>/archived_sessions`.
Imports and hooks exclude Claude `subagents` directories and Codex sessions whose
original metadata identifies them as subagents, including approval agents.
The profiles default to `~/.claude` and `~/.codex`, respectively. The Claude-only
example above leaves Codex and OpenCode configuration and history untouched.
Selection does not remove earlier registrations or memories from other clients.

Setup merges hooks into Claude's `settings.json` or Codex's `hooks.json`,
preserving personal hooks and the existing `unslop` hook. Reruns add no duplicate
managed hooks. Auto-save runs on
`Stop`, `PreCompact`, and `SessionEnd`. Stop and SessionEnd saves run in the
background. **In Codex, review and trust the installed hooks through `/hooks`
before auto-save can run.** See the [Codex hooks documentation](https://learn.chatgpt.com/docs/hooks).
Antigravity, OpenCode, and Pi receive MCP registration only. Setup reports
that automatic capture is unavailable and imports none of their history.

Each transcript files into its project's wing. Capture reads the working
directory the transcript records, resolves it to the main checkout of its Git
repository (so linked worktrees and subdirectories share one wing), and names
the wing after that directory using MemPalace's wing slug rule: `Acme-Portal`
becomes `acme_portal`. Sessions started in the home directory use MemPalace's
per-machine wing, such as `linux_workstation`. On its own, MemPalace's importer
files every AI-client transcript into one `wing_api` wing, so every search mixes
projects. Palaces imported that way can be split with
`mempalace wings split`.

Imports use MemPalace's conversation importer, leave source files unchanged,
and can create the memory store and download an embedding model on first use.
MemPalace skips unchanged transcripts on repeat imports and tracks progress so
you can rerun setup after a failed import. No separate `mempalace init` is needed
for this transcript workflow. Project ingestion remains a separate choice.
Memory stays in the configured MemPalace store, outside this repository.
Beads and project documents keep their existing responsibilities.

Capture never records an unsupported transcript as imported, even when the
upstream importer exits successfully. Setup logs each one, imports the rest, and
reports how many it skipped. An empty or failed Codex session has no conversation
to file, so it stays skipped. Other import failures still stop setup. Hook
failures, unsupported transcripts included, leave the transcript pending for
retry. Remove the temporary build after an official release passes the legacy
and current Codex capture tests.

Setup preserves existing MemPalace entries and disabled state. For Claude and
Codex capture, local `mempalace-mcp` entries can supply `--palace`, `--backend`,
and environment values. Disabled entries skip hooks and import. Custom commands,
remote connections, or unsupported arguments cause capture setup to stop with
an explanation, preserving the registration. New entries disable Chroma telemetry.

Each import and auto-save appends one JSON line to
`${XDG_STATE_HOME:-~/.local/state}/agents-grimoire/mempalace/capture.log` with
its UTC time, client, status, transcript file name, and wing. Failures also record
the exit code and the exception type names from MemPalace's error output. The log
never includes transcript content or MemPalace's error messages, which can quote
it. Rerun setup to retry history imports. To disconnect MemPalace,
remove its MCP entry and the hooks marked `# agents-grimoire: mempalace` from that
client's settings.

### Human comprehension and oversight

Use Floorplan to explore a codebase, Archify to explain one design question,
and Hunk to discuss changed lines with an agent in a terminal. Install any of
them on demand, or install the group into selected harnesses.

```bash
./setup.sh --only=claude,codex --install-human-oversight-tools none
```

This command registers the oversight tools in isolation. Hunk's terminal binary
is a separate prerequisite. See the [installation and workflow guide](docs/human-oversight.md)
for individual tools, compatibility, removal, and Neovim and Lazygit examples.
The [upstream evaluation](docs/human-oversight-evaluation.md) covers all four
candidates, including the decision to defer Review Guide from managed setup.

### TokenEconomizer

[TokenEconomizer](https://github.com/microsoft/TokenEconomizer) observes agent
sessions, proposes restrictions for unused tools, and redirects repeated failure
loops. Install the bundle and register it for selected Claude Code and Codex clients:

```bash
./setup.sh --only=claude,codex --install-tokeneconomizer --with-tokeneconomizer none
```

The two flags are independent:

- `--install-tokeneconomizer` fetches commit
  [`e428fc9`](https://github.com/microsoft/TokenEconomizer/commit/e428fc91b0f8ffecb5a596d56b14fe2f1485a5f9),
  builds upstream's self-contained bundle, and verifies its runtime before
  publishing it under `~/.local/share/agents-grimoire/tokeneconomizer/marketplace`.
  It requires Git, Python 3.10 or newer, and network access on the first install.
  A valid installation at the pinned revision is reused. This flag alone neither
  registers clients nor initializes learned state.
- `--with-tokeneconomizer` registers that bundle through each client's native
  plugin commands. It requires Python 3.10 or newer and the installed bundle,
  or the install flag in the same invocation. It respects `--only`, `--skip`,
  `CLAUDE_CONFIG_DIR`, and `CODEX_HOME`. Antigravity, OpenCode, and Pi
  registration are skipped with an explanation. Upstream has additional client
  support, but this installer currently integrates Claude Code and Codex only.

Setup requires Claude Code 2.1.300+ or Codex 0.153.1+ for registration. It reports
when a client is newer than upstream's tested range, which ends at Claude Code
2.1.310 and Codex 0.164.0 for this pin. Verify hook behavior on newer clients.

On first registration, setup creates `~/.tokeneconomizer/config.json` with
`toolprune=propose`, `microskills=off`, and `loopguard=nudge`. These settings are
shared across clients. `TOKENECONOMIZER_HOME` changes the state directory.
Existing settings files are preserved, including settings that enable automatic
pruning. Repository settings and `TE_*` environment overrides still take precedence.
Setup preserves disabled plugins and refuses to replace a marketplace registered
from a different source. It leaves personal, `unslop`, and MemPalace hooks intact.

Restart the selected clients after registration. In Codex, review and trust the
plugin's hooks through `/hooks`, then restart again. Setup does not approve hooks.
In Claude Code, run `/tokeneconomizer:toolprune refresh-catalog` once and after
client updates. Check `/tokeneconomizer:status` in Claude Code or
`$tokeneconomizer:status` in Codex. See the
[upstream plugin guide](https://github.com/microsoft/TokenEconomizer/blob/e428fc91b0f8ffecb5a596d56b14fe2f1485a5f9/plugin/README.md)
for per-repository configuration and troubleshooting.

The loop guard makes additional model calls through the agent's existing login
and consumes its quota. Learned state stays on disk, while judge calls send
session-derived information through that agent's model provider. Micro-skills can
add further model calls if enabled. Setup performs no model calls and imports no
session history. Measure costs and task completion before enabling automatic
pruning. In Codex, pruning can disable collaboration, goals, and image viewing.

Rerunning both flags retains the pinned revision and refreshes enabled native
installations. A future grimoire pin update builds and verifies the replacement
before replacing the managed bundle. Failed builds leave the previous bundle
intact. Keep the installed marketplace directory in place.

Before uninstalling, run `toolprune restore` for each affected repository and
client. Then use the native commands for the client being removed:

```bash
claude plugin uninstall tokeneconomizer@tokeneconomizer
claude plugin marketplace remove tokeneconomizer
codex plugin remove tokeneconomizer@tokeneconomizer
codex plugin marketplace remove tokeneconomizer
```

Uninstalling leaves learned state on disk. The grimoire's `disconnect` command
only disconnects souls; it does not uninstall this plugin.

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
integration for Claude Code, Codex, Antigravity, OpenCode, and Pi; this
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

The flag is independent of `--install-review-tools`; combine them to install both
toolsets. Semgrep, Bandit, and `govulncheck` remain under the review-tool option.
Reviews prefer a project's existing scanner, and the skills do not install tools
during an audit. This option installs the scanner without running scans or adding
hooks or CI.

The installer is [security/install-gitleaks.py](security/install-gitleaks.py).
Its pinned checksums come from the
[official 8.30.1 release](https://github.com/gitleaks/gitleaks/releases/tag/v8.30.1).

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
Keep npm's global bin directory in `PATH`. Passing both reviewer flags installs
OCR once. Ordinary setup detects an existing OCR installation without installing
packages.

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
from Lauren Tan and `deprecation-and-migration` from Addy Osmani.

The local [incremental-implementation skill](skills/incremental-implementation/SKILL.md)
replaces the former Addy Osmani import with self-contained guidance for staged work.
Its design draws on Addy's [incremental delivery](https://github.com/addyosmani/agent-skills/blob/main/skills/incremental-implementation/SKILL.md),
Matt Pocock's [behavior-focused testing](https://github.com/mattpocock/skills/blob/main/skills/engineering/tdd/SKILL.md),
ECC's [contract verification](https://github.com/affaan-m/ECC/blob/5064474d4d762dc9640234a41617cccb79185cec/skills/contract-first/SKILL.md),
and pstack's [runtime evidence](https://github.com/cursor/plugins/blob/main/pstack/skills/blast-radius/SKILL.md).
These are design references, not required companion skills.

### Vendored skills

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
[subtrees.cfg](.devops/scripts/subtrees.cfg). To update an import, and for the
upstream revision each adaptation was reviewed against, see
[Maintaining the grimoire](docs/maintaining.md).

For security reviews, `security-best-practices` covers Python,
JavaScript/TypeScript, and Go. The adapted `security-review` covers Java, PHP,
Ruby, and Rust. Mixed-language reviews use both where relevant and return one
report. General debugging does not activate either workflow.

Both security workflows use the same
[secret-scanning guidance](skills/security-best-practices/references/secret-scanning.md).
They prefer the project's deterministic scanner, then investigate candidates and
runtime disclosure paths. The optional Gitleaks runner emits finding locations
without credential values or source excerpts. It distinguishes findings from
failures and records the scan scope, scanner version, configuration, baseline,
and coverage limits. It does not install scanners or change hooks, allowlists,
or baselines. Gitleaks remains optional for setup and the skill collection;
`setup.sh --install-security-tools none` installs it only when requested.

`retro` is a manual retrospective on the current or named coding session. It
returns proposed environment improvements without changing instructions or filing
issues. Its `writing-for-agents` dependency covers instruction structure and skill
discovery; `technical-writing` covers human documentation, and `unslop` reviews prose.

The manual skills are `blast-radius`, `create-verification-skill`,
`improve-codebase-architecture`, `retro`, `technical-writing`, and `unslop`.

## Structure

```text
agents-grimoire/
├── agents/        # Agent definitions
├── claude/        # Claude-only instructions imported by the generated wrapper
├── codex/         # Codex permission configuration
├── commands/      # Slash commands
├── docs/          # Background research and maintainer notes
├── instructions/  # Cross-CLI rules: the engineering baseline and the authority policy
├── licenses/      # Notices for vendored skills and adapted rules
├── mcp/           # Optional Serena, codebase-memory, and MemPalace installers
├── open-code-review/  # Global Open Code Review rules
├── opencode/      # OpenCode config installer
├── plugins/       # Optional TokenEconomizer and human oversight installers
├── security/      # Optional Gitleaks installer
├── shared/        # Client configuration utilities shared by setup scripts
├── skills/        # Skills, one directory each with a SKILL.md
├── souls/         # Personalities installed as global instructions
├── tests/         # Setup and skill contract tests
└── .devops/       # Subtree import catalog and update script
```

## Testing

Run the full automated suite with:

```bash
./tests/verify.sh
```

Verification requires Python 3.11 or newer. Every check uses temporary home
directories and local fixtures. None installs packages, downloads tools, or
reads your history. The `verify` GitHub Actions workflow runs `verify.sh` on
every pull request and on pushes to `master`, in a `python:3.12-slim` container.
`verify.sh` runs these, and each can also run on its own:

| Command | Checks |
| :--- | :--- |
| `tests/setup-smoke.sh` | Installer behavior across all CLIs, preservation of personal files, prerequisite checks, and optional-tool flag routing |
| `python3 tests/codex-permissions-smoke.py` | Global Codex permission defaults, existing config preservation, backups, reruns, custom profiles, and client selection |
| `tests/strand-weaver-smoke.sh` | Strand Weaver's static contract, plus live Beads checks in a temporary git repository when `bd` is installed |
| `python3 tests/prompt-hook-smoke.py` | The `unslop` prompt hook merge |
| `python3 tests/opencode-instructions-smoke.py` | The OpenCode `instructions` merge |
| `python3 tests/pi-serena-smoke.py` | Pi setup and Serena registration |
| `python3 tests/code-intelligence-smoke.py` | Installing both bundled code tools, client selection, archive verification, configuration preservation, and reruns |
| `python3 tests/skill-contract-smoke.py` | Manual-skill metadata alignment across Claude, Codex, and OpenCode |
| `python3 tests/skill-pilot-smoke.py` | The verification-skill and migration pilots described in [Maintaining](docs/maintaining.md#pilot-fixtures) |
| `python3 tests/secret-scanner-smoke.py` | The Gitleaks runner's output boundary and failure handling |
| `python3 tests/security-tools-smoke.py` | Gitleaks download failures, checksum and executable verification, platforms, upgrades, and repeat runs |
| `python3 tests/mempalace-smoke.py` | MemPalace installation, configuration, capture, selection, and repeat imports |
| `python3 tests/tokeneconomizer-smoke.py` | Pinned bundles, native plugin registration, client selection, preserved settings and hooks, and failure handling |
| `python3 tests/human-oversight-smoke.py` | Optional tool selection, pin validation, update failures, native plugin lifecycle, and skill link preservation |

These opt-in checks need installed tools and are not part of `verify.sh`:

```bash
# Real Gitleaks scans of disposable filesystem and Git-history fixtures.
# Without an installed gitleaks, these checks report as skipped.
GITLEAKS_BIN=/path/to/gitleaks python3 tests/secret-scanner-smoke.py

# Storage checks against an installed MemPalace 3.12.0+grimoire.1, using synthetic
# transcripts, temporary SQLite storage, and a local fake embedding endpoint.
python3 tests/mempalace-native.py --bin-dir ~/.local/bin

# Native manual-skill behavior in installed clients.
python3 tests/skill-invocation-native.py
python3 tests/skill-invocation-native.py --client opencode
```

The native skill checks use temporary homes and projects with a localhost provider
that rejects inference. They check automatic omission, an automatic control skill,
and explicit expansion of all six manual skill bodies. The Claude check also verifies
that the standing `unslop` hook works, then removes the fixture hook before
checking explicit commands. The OpenCode check requires OpenCode 2 or newer. It
supplies the authority policy through project `AGENTS.md` and the baseline through
the global `instructions` list. Setup puts both files in the global list, so the
check does not cover the authority policy's global path. Its skills are only in
`~/.agents/skills`, so the check shows OpenCode finds them in the shared folder.
They need permission to bind localhost sockets, use no account credentials, and
call no model.

None of these tests show that a model follows the instructions.
[`tests/skill-scenarios.md`](tests/skill-scenarios.md) lists manual checks for that.
