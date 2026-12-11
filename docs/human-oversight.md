# Human comprehension and oversight

Use these tools to follow an implementation from architectural decisions to the
lines that implement them. Review the changed source, test results, and
independent findings before deciding whether to approve a change.

| When you want to… | Use |
| --- | --- |
| Explore an unfamiliar codebase, follow a flow across modules, or see where a feature landed | Floorplan |
| Discuss a proposed system before its code exists | Floorplan blueprint for the whole system, or Archify for one question |
| Explain a sequence, data flow, schema, topology, or business process | Archify |
| Inspect specific changed lines, ask questions, or discuss independent findings on the diff | Hunk |
| Walk through a substantial branch in implementation order and keep the narrative | Review Guide, evaluated separately and deferred from managed setup |
| Stage changes, manage branches and worktrees, or commit | Lazygit |
| Assess correctness | Independent review, tests, linters, and security scanners |

Serena and codebase-memory give agents structural and symbol-level evidence.
Open Code Review and the existing reviewer workflows assess changes. Keep
conversations about generated artifacts out of persistent agent memory unless
you choose to capture a lasting decision.

## Install, update, and remove

Run these commands from the Agents-Grimoire checkout on Linux or macOS with
Python 3.10 or newer. Git is required on the first fetch and whenever the
upstream pin or the installer's `BUNDLE_FORMAT` changes.
The commands use the same `--only` and `--skip` harness names as ordinary setup.

```sh
./setup.sh oversight install floorplan --only=codex
./setup.sh oversight install hunk,archify --only=pi,opencode
./setup.sh --only=claude,codex --install-human-oversight-tools none
./setup.sh oversight fetch floorplan,archify
```

Both install forms fetch and register the selected tools. The group flag
selects Floorplan, Hunk's review skill, and Archify. It accepts optional `none`.
Run ordinary setup and its other tool flags in a separate command. Installation
skips unsupported registrations and requires at least one compatible, installed
harness. Use `fetch` to download packages for standalone use. It writes only to
managed package storage. Restart Claude Code, Codex, or OpenCode after
installation. Run `/reload` in Pi. Setup preserves existing skill files and
links at the destination and reports conflicts.

| Harness | Floorplan | Where setup registers Hunk and Archify | Shared skill discovery |
| --- | --- | --- | --- |
| Claude Code | Native user plugin | `~/.claude/skills/` or `$CLAUDE_CONFIG_DIR/skills/` | Outside this validation |
| Codex | Native user plugin | `~/.agents/skills/` | Reads the shared links it creates |
| Pi | Standalone or switch harness | `~/.agents/skills/` | Reads it whatever `PI_CODING_AGENT_DIR` is |
| Pi Poly Agent | Standalone or switch harness | `~/.agents/skills/` | Its Pi reads the shared links |
| OpenCode | Standalone or switch harness | `~/.agents/skills/` | Also reads `~/.claude/skills/` and keeps the `~/.agents/skills/` copy of a duplicate |
| Gemini CLI | Standalone or switch harness | No direct registration | Discovers both skills from `~/.agents/skills/` |
| Antigravity | Standalone or switch harness | `~/.agents/skills/` | Reads the shared links |

Earlier versions linked OpenCode's and Pi's skills into `~/.config/opencode/skills/`
and Pi's `skills/` folder. Installing or removing for OpenCode or Pi deletes an old
link there that points at the managed skill, and keeps anything else.

`--only` and `--skip` select which registrations setup writes. Other harnesses
may discover the same links when they read a shared directory. For example, a
Codex-only install can make Hunk and Archify visible in Gemini CLI. Catalog
discovery confirms visibility. The [evaluation](human-oversight-evaluation.md#validation-record)
records which workflows were exercised. [Gemini skill discovery](https://geminicli.com/docs/cli/skills/)
· [OpenCode skill discovery](https://opencode.ai/docs/skills/)
· [Pi skill discovery](https://github.com/earendil-works/pi/blob/main/packages/coding-agent/docs/skills.md)

From any shell, use Floorplan's Node scripts and workflow specification, Hunk's
external `hunk` binary, or Archify's Node CLI.

Floorplan and Archify need Node.js 18 or newer. Archify's normal `finalize`
workflow also requires Chrome, Chromium, or Edge for its browser check.
`ARCHIFY_CHROME` selects a supported browser executable. For Hunk, install the
binary from its [v0.25.0 release](https://github.com/modem-dev/hunk/releases/tag/v0.25.0)
or use `npm install -g hunkdiff@0.25.0` with Node.js 22 or newer. Check the
standalone archive against the release's `SHA256SUMS` before extracting it.
Use the same Hunk release as the skill so their session commands agree.
[Archify browser requirements](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/references/delivery-contract.md#automated-browser-evidence)

To update, update Agents-Grimoire and rerun the same command. The installer
reuses a valid package when the receipt matches both the pinned commit and
`BUNDLE_FORMAT`. A change to either requires Git to refetch and stage the
replacement. Floorplan uses each harness's native plugin manager.
If you already use upstream's marketplace, keep that installation or remove
its registration yourself before switching to the pinned one.

For npm or default install-script installations on Hunk 0.20 or newer, update
the binary with `hunk update 0.25.0`. For other installations or older releases,
use the original installer or package manager to select the matching release.
Plain `hunk update` installs the newest release, which may not match the pinned
skill. [Update Hunk](https://github.com/modem-dev/hunk/blob/v0.25.0/README.md#update-hunk)

```sh
./setup.sh oversight remove all --only=claude,codex,pi,opencode
```

Removal deregisters the selected profiles and leaves the shared packages in
`~/.local/share/agents-grimoire/oversight/`. Codex, Antigravity, OpenCode, and Pi
share the managed links in `~/.agents/skills/`. Selecting any of them removes those
links, so every harness that reads that folder loses discovery through them after it
reloads or restarts. Separately registered links remain available.
Once all profiles are deregistered, you can delete the package directory there.
Remove the Hunk binary through its package manager or delete the standalone
distribution from where you extracted it. Projects and generated review
artifacts have their own lifecycles. Oversight setup runs independently of
ordinary setup. It installs no hooks, starts no services, and touches no Git
pager or editor configuration.

## Use the tools before implementation

For a design question, ask Archify for a specific view. For example, ask it to
show how a retry moves through the worker and queue, including the condition
that sends a job to the dead-letter queue. Give it a private output directory
outside the checkout and identify assumptions explicitly. Open the HTML from
Neovim's terminal or your file browser. Review the proposed branches and
responsibilities before anyone implements them.

For a whole planned system, ask Floorplan in Claude Code or Codex to make a
blueprint from the specification. For an existing codebase, open its current
map and trace where the proposal would fit. The blueprint workflow describes
planned components. Source scanning describes a checkout. Keep the proposal
and the current map in separate directories.
[Floorplan blueprint workflow](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/skills/floorplan/SKILL.md#nothing-built-yet-draw-a-blueprint)

## Use the tools after implementation

1. Have the implementation agent finish the code and its tests. Run the
   repository's verification and independent review against the same revision.
2. Open Claude Code or Codex from the feature worktree. Ask Floorplan to map the
   checkout or refresh its map and show recent work. This works after another
   harness has written the code. Open `floorplan/index.html` and check the
   paths behind any surprising relationships.
3. For a substantial change, use a Markdown walkthrough in implementation
   order. Record the base and head commit, explain each decision beside its
   source path and line range, and link to the corresponding test or finding.
   Keep the guide outside the checkout. Review Guide's optional upstream
   workflow is described in the [evaluation](human-oversight-evaluation.md#review-guide).
4. Open Hunk in the same worktree to discuss the actual diff. Ask the agent to
   summarize just the changes that bear on your question. Use Archify for a
   separate diagram if a particular interaction still needs explanation.
5. Check the evidence that matters and make the approval decision. Label the
   source observation, deterministic scan result, runtime observation, test
   result, or interpretation when recording a claim. For a small change,
   Lazygit and the verification results may be enough.

### Floorplan from a terminal

Ask Claude Code to use `/floorplan:floorplan`, or Codex to use the installed
`$floorplan` skill. To inspect an existing map offline, open its HTML directly.
To scan without an agent, run the following from the target worktree.

```sh
floorplan="$HOME/.local/share/agents-grimoire/oversight/floorplan/skills/floorplan"
node "$floorplan/scripts/scan.mjs" --unattended --json .
node "$floorplan/scripts/status.mjs" --unattended --json .
```

To build, supply `floorplan/architecture.json` and any description files using
the upstream schema. Then run `node "$floorplan/scripts/build.mjs" --unattended
--json .`. The scripts never call a model in this mode. A complete unattended
generation workflow requires a caller to supply the authored JSON. Use the
native integrations for interactive authoring even if implementation happened
in Pi or OpenCode. There is no Grimoire-specific workflow runner.
[Unattended workflow](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/docs/unattended.md)

### Hunk from a terminal

Open a terminal in the worktree you intend to review. Use `hunk diff` for
working changes, `hunk diff main...HEAD` for a committed branch against
`main`, or `hunk show HEAD` for one commit. Keep the TUI open and ask an agent
in another terminal to use the Hunk review skill on that worktree.

```sh
hunk session list --json
hunk session review --repo "$PWD" --json
hunk session comment list --repo "$PWD" --type all --json
```

Use a session ID when several windows point to the same worktree. In the TUI,
press `a` to show agent notes. Move the cursor to the code and press `c` to
write a human note. Save it with `Ctrl-S`. Ask the agent to retrieve notes with
`comment list --type user` and reply using the returned `noteId`. A sandbox
that blocks localhost prevents live control. In that case, use the documented
`--agent-context` JSON sidecar and review the diff in Hunk yourself.
[Hunk agent workflows](https://github.com/modem-dev/hunk/blob/v0.25.0/docs/agent-workflows.md)
· [Hunk keybindings](https://github.com/modem-dev/hunk/blob/v0.25.0/docs/keybindings.md)

Have the independent reviewer confirm the base, head revision, worktree, and
target hunk before importing its findings into Hunk. Use
`hunk session comment apply --repo "$PWD" --stdin < "$findings_json"` with the
documented batch schema. Prefix each summary with its origin and severity, for
example `Independent review (Open Code Review, major)`. Use
`Implementation rationale` for the author's notes. For a portable sidecar, use
the per-annotation `author` field and start a new TUI with
`hunk diff main...HEAD --agent-context "$findings_json"`. A live reload rejects
sidecar paths outside the window's original review root. Leave findings without
an anchor in the diff in the independent report. Link to that report from the
Markdown walkthrough if it informs the review. Grimoire does not funnel or post
review output automatically. Open Code Review's delegation CLI returns scope
and rules to the reviewer. Use the reviewer's actual findings for the notes.
[Hunk batch commands](https://github.com/modem-dev/hunk/blob/v0.25.0/docs/agent-workflows.md)
· [Sidecar example](https://github.com/modem-dev/hunk/blob/v0.25.0/examples/3-agent-review-demo/agent-context.json)
· [Open Code Review delegation](../README.md#open-code-review-delegation)

For Neovim or AstroNvim, open the worktree and use `:terminal hunk diff`.
If Neovim has a different working directory, use
`:lcd /absolute/path/to/worktree` first. From Lazygit, you can add this to your
own `customCommands` list. It opens the TUI for the repository Lazygit is
already managing.

```yaml
customCommands:
  - key: "<c-h>"
    context: "files"
    description: "Open Hunk review"
    command: "hunk diff"
    output: terminal
```

[Upstream Lazygit custom commands](https://github.com/jesseduffield/lazygit/blob/master/docs/Custom_Command_Keybindings.md)

### Archify from a terminal

Ask the agent to use `archify`. The installed skill generates artifacts on
request and defaults to a private directory outside the checkout. For an
existing architecture, ask it to cite source ranges and label inferred edges.
For a planned system, describe the assumptions and use an illustrative diagram.
The core skill includes a CLI for validating a typed JSON diagram, rendering
HTML, and collecting browser evidence.

```sh
archify="$HOME/.local/share/agents-grimoire/oversight/archify/archify"
review_dir="$(mktemp -d)"
ARCHIFY_UPDATE_CHECK_DISABLED=1 node "$archify/bin/archify.mjs" finalize sequence \
  "$archify/examples/cache-miss-request.sequence.json" "$review_dir/cache.html" --json
```

Set `ARCHIFY_UPDATE_CHECK_DISABLED=1` before starting the harness if you want to
suppress the stable-release manifest request and reminder state from skill
runs. The self-contained HTML supports interactive navigation without a local
server. Inspect the HTML yourself before sharing it or using it to explain the
design. The browser check reports rendering evidence.
[Archify delivery contract](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/references/delivery-contract.md)

## Keep review artifacts local

Run each tool from the worktree you want to review. Record its absolute path,
branch, head, and comparison base with any export. For a dirty worktree,
preserve a private patch or use a new artifact when the diff changes. Use
`git status --short` before staging or publishing.

| Artifact | Location and lifetime |
| --- | --- |
| Floorplan map | `floorplan/` in the reviewed worktree. A successful build writes an ignore file there. For an interrupted first scan or an already-tracked directory, check Git status yourself. Use `status.mjs` to check staleness and refresh as needed. Retain the JSON, descriptions, and HTML together if you want to regenerate the map. |
| Hunk notes | Keep a named JSON sidecar outside the checkout, or save the `comment list --type all --json` output before switching to a new diff. Verify anchors after reload. Close the TUI when done, and use Hunk's documented comment commands to remove specific notes. Hunk keeps its own preferences and state under its XDG directories. |
| Archify diagram | Write the candidate JSON, HTML, and receipts to the private output directory you choose. Keep the JSON for edits and replace or regenerate the HTML when source changes. Keep provenance with the artifact if you rely on its evidence claims. |
| Review Guide | The upstream script writes `REVIEW-GUIDE-<branch>.md` into the worktree and includes the diff. Move it outside the checkout or exclude the path locally before generating. Compare its embedded `headCommit` to `git rev-parse HEAD` and regenerate explicitly. |

Before sharing, inspect the artifacts for source excerpts, system names,
internal URLs, comments, and secrets. A model may read repository content
through its existing provider credentials. Generated diagrams and walkthroughs
can be wrong about behavior even when their paths resolve. Capture intentional
architecture documentation using the project's ordinary documentation review.
See the [upstream evaluation](human-oversight-evaluation.md) for network and
local service details.

## Manual acceptance

Use a disposable clone with a linked worktree and a short, committed change.
Use a non-sensitive repository for model requests. Try each stage independently.

1. Install the group into disposable client profiles, repeat installation, and
   remove it for one profile. Check the native plugin lists and skill
   directories. Check that existing settings and skill paths survive.
2. From the worktree, ask Floorplan in each native harness to generate a map.
   Open the HTML, compare a mapped file and a proposed flow to the source,
   change the checkout, and refresh. Test the browser Ask bar separately
   because it runs a model through your harness.
3. Start Hunk on the worktree's branch diff. Have an agent label and apply one
   independent finding. Write a human note in the TUI and ask the agent to
   retrieve and reply to it. Repeat with two worktrees and verify that the
   session target disambiguates them.
4. Ask Archify for a source-backed diagram with `local-only` links. Verify
   the pinned revision and file range in the receipt and in Git. Open the
   HTML offline and follow two paths through it.
5. To evaluate Review Guide manually under the upstream terms, use a
   separate disposable worktree. Build a guide, check its diff against
   `git diff <base>...HEAD`, and open the Markdown locally. If trying the
   reader, start it on loopback, send one question and one finished review,
   then stop it. Repeat with a new head to test stale guide handling.

`python3 tests/human-oversight-smoke.py` runs the offline installer tests.
Routine verification uses local doubles. The manual checks that ask a model
or require a terminal or browser run separately.
