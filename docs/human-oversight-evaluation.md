# Human oversight tool evaluation

Upstream releases, source trees, and public issues checked on 2026-11-30.
The [installer](../plugins/install-human-oversight.py) holds the adopted pins.
It fetches each commit from upstream and checks the fetched object ID before
copying the upstream package. Grimoire ships only the installer. The installed
packages retain their licenses.

| Tool | Decision | Release or revision | License |
| --- | --- | --- | --- |
| Floorplan | Adopt the native plugin and its standalone scripts | [0.11.0, released Nov 18](https://github.com/haydenschmitty/floorplan/releases/tag/floorplan--v0.11.0), [`94f81b463b7617e06d873ac71323ce71644c8399`](https://github.com/haydenschmitty/floorplan/commit/94f81b463b7617e06d873ac71323ce71644c8399) | [MIT](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/LICENSE) |
| Hunk | Adopt the review skill, use an external binary | [0.25.0, released Nov 11](https://github.com/modem-dev/hunk/releases/tag/v0.25.0), [`03f7ea41946da29e6e814165af70247fdca03912`](https://github.com/modem-dev/hunk/commit/03f7ea41946da29e6e814165af70247fdca03912) | [MIT](https://github.com/modem-dev/hunk/blob/v0.25.0/LICENSE) |
| Archify | Adopt the core skill with explicit-use and private-output defaults | [3.3.3, released Nov 30](https://github.com/tt-a1i/archify/releases/tag/v3.3.3), [`2e11f96b56e28ac7061cc82b4f9f7ba38bcbba4d`](https://github.com/tt-a1i/archify/commit/2e11f96b56e28ac7061cc82b4f9f7ba38bcbba4d) | [Apache-2.0](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/LICENSE), with [notices](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/NOTICE) |
| Review Guide | Defer managed installation pending an explicit license | No tags or releases. Upstream [`273fb86839a08bbae2ecc1a407ccc739608ddc5c`](https://github.com/monkey-hq/review-guide/commit/273fb86839a08bbae2ecc1a407ccc739608ddc5c), Nov 17 | No license in the pinned tree and no license reported in the [repository metadata](https://api.github.com/repos/monkey-hq/review-guide) |

For MIT code, retain copyright and permission notices when redistributing.
For Archify, retain the Apache license, applicable notices, and third-party
license files. Mark any changes if you redistribute a modified package.
Floorplan's bundled layout engine and fonts have separate EPL-2.0 and SIL OFL
notices. Archify preserves historical MIT grants and lists third-party work.
[Floorplan redistribution details](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/docs/privacy-and-security.md)
· [Archify third-party notices](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/THIRD_PARTY_NOTICES.md)

## Floorplan

Floorplan combines a local scan with a model-authored explanation. The scripts
find files, imports, and supported patterns for routes and requests. The model
names modules, clusters files, and adds descriptions, flows, and recent-work
rationale. The interactive HTML lets a reader move from subsystems to file
cards and compare the map to the code. It can also build a blueprint from a
written specification. The [Brewline demo](https://haydenschmitty.github.io/floorplan-demo/)
is an interactive sample with a scripted conversation. The tagged README
links a [current video walkthrough](https://youtu.be/NTUUzC7L_NQ).
[Extraction, matching, and blueprint design](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/docs/how-it-works.md)

The maintained pre-1.0 release has regression tests and runtime checksums.
Scans can miss supported-looking patterns or report false positives. An open
report tracks large-repo description effort and mapping gaps. Use the map to
find source worth reading and keep deterministic verification in the existing
tools. Floorplan gives a human a navigable account of the whole system.
Serena and codebase-memory still supply agent-side queries. Archify can render
a single diagram without producing and maintaining that map.
[Release history](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/CHANGELOG.md)
· [Large-codebase report](https://github.com/haydenschmitty/floorplan/issues/95)

Both native plugins contain the same skill. The Claude workflow has scoped
Bash allowances for Floorplan's scripts. Both manifests ship without MCP
registration or hooks. Fetching a standalone package makes Node scripts and
`workflow.json` available. A custom driver would have to orchestrate the model
jobs and feed back JSON. Using a separate native harness for comprehension
already covers a Pi or OpenCode implementation in the same worktree.
Run at the exact worktree root because the multi-repo scanner skips duplicate
worktrees encountered in a broader scan.
[Native manifests and local installation](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/docs/development.md)
· [Unattended contract](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/docs/unattended.md)

Node and Git run locally. The scripts have no package dependency install or
telemetry. Interactive authoring and Ask read project files under supported
Claude or Codex authentication and can transmit those inputs to the model
provider. No separate key is required. The HTML works offline. Interactive
Ask uses Floorplan's token-protected loopback server and a read-only harness
run. Use `node floorplan/serve.mjs --stop` to stop the viewer server. Claude's
optional local project note and waitlist are separate choices. Set
`FLOORPLAN_NO_PROMPTS=1` to suppress the waitlist prompt. The optional Claude
app path offers to upload map data to your account. Review exports and raw JSON
for sensitive information. Upstream redacts known secret patterns in the
rendered map, with separate inputs remaining on disk.
[Privacy and data flows](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/docs/privacy-and-security.md)
· [Project writes and Git ignores](https://github.com/haydenschmitty/floorplan/blob/floorplan--v0.11.0/docs/project-files.md)

## Hunk

Hunk's live session can navigate a review window, apply comments at exact
diff anchors, retrieve human notes, and thread replies. Those operations add
review collaboration to a terminal workflow. Keep Lazygit for worktree,
staging, and commit tasks. A JSON sidecar can carry another reviewer's
findings, with an author field and line ranges. Session input can also be
batched over stdin. Verify the anchors against the current diff. The CLI
cannot author notes with human provenance. In 0.25.0, the default comment
list returns live agent comments. Use `--type user` or `--type all` to retrieve
human notes and look for `noteId` in that output.
[Agent workflows](https://github.com/modem-dev/hunk/blob/v0.25.0/docs/agent-workflows.md)
· [Versioned skill](https://github.com/modem-dev/hunk/blob/v0.25.0/packages/hunk/skills/hunk-review/SKILL.md)

Hunk has active pre-1.0 releases. Its worktree session-matching issue is closed.
Select the target worktree's root or use the specific session ID. Sandboxes that
block loopback can return an empty session list even when the UI is open.
The TUI starts an authenticated local broker for session commands on demand.
The broker exits when idle. Grimoire registers neither the broker as a
background service nor the optional Hunk MCP interface. Review notes can include
diff excerpts or sensitive paths, whether saved by Hunk or exported as JSON.
Treat the exports as private review data.
[Hunk 0.25.0 release](https://github.com/modem-dev/hunk/releases/tag/v0.25.0)
· [Worktree issue](https://github.com/modem-dev/hunk/issues/95)
· [Broker source](https://github.com/modem-dev/hunk/blob/v0.25.0/packages/hunk/src/session/broker/brokerServer.ts)

Local diffs and comments need no Hunk account or API key. An agent that reads
the review still uses its own provider. The pinned binary has startup update
notices, which can be disabled with `HUNK_DISABLE_UPDATE_NOTICE=1`, and an
explicit feedback command that submits to Modem. Hunk also supports optional
third-party extensions and remote review integrations. Grimoire installs none
of those. There was no telemetry measurement for the binary in this evaluation.
Installing the skill directly from the pinned Git tree keeps Grimoire out of
global package installation and platform-specific binary releases.
[Binary requirements](https://github.com/modem-dev/hunk/blob/v0.25.0/README.md#install)
· [Update channels](https://github.com/modem-dev/hunk/blob/v0.25.0/README.md#update-hunk)
· [Update notice source](https://github.com/modem-dev/hunk/blob/v0.25.0/packages/hunk/src/core/process/updateNotice.ts)
· [Feedback data and endpoint](https://github.com/modem-dev/hunk/blob/v0.25.0/docs/feedback-plan.md)

## Archify

The core skill turns typed JSON into offline, interactive HTML. Its ten native
diagram types are architecture, workflow, sequence, dataflow, lifecycle, ERD,
class, tree, timeline, and waterfall. It also has an explainer format,
architecture comparison, and optional story and export workflows. The UI
supports focus, route exploration, and type-specific interactions. The
self-contained HTML and source JSON can be retained independently. Export
formats vary by workflow, including SVG and optional video tooling. Use
Archify for targeted questions, such as a single request sequence or a process
that has no code. Use Floorplan for ongoing repository exploration.
[Upstream formats and scenarios](https://github.com/tt-a1i/archify/blob/v3.3.3/README.md)

The maintained 3.x skill includes a dependency-free Node 18+ CLI and
schema validators. Bun, a package manager install, and MCP are unnecessary for
the core workflow. Chrome, Chromium, or Edge is required for full `finalize`.
A successful schema check alone does not prove everything fits the viewport.
Browser receipts verify rendering properties. For repository-backed diagrams,
JSON citations can point to committed source ranges and use `local-only`
links. The code author still has to verify what those ranges establish.
Grimoire installs the core `archify` folder with its bundled notices and
omits the `archify-pr` companion and external harness integrations. Upstream
supports an on-demand rules line. Its default skill also offers unsolicited
explainers and writes to `.archify/` in the working directory. Setup adapts
only the installed `SKILL.md` to activate on-demand mode and place artifacts in
a private directory by default. To use Archify with an unsupported harness,
call the renderer with JSON directly.
[Core skill and type router](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/SKILL.md)
· [Source evidence](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/references/repository-authoring.md)
· [Viewport issue](https://github.com/tt-a1i/archify/issues/356)

The renderer needs no provider key. Model-assisted authoring uses the chosen
harness. The base artifact renders offline. Browser, version-check, and
optional feature behavior still matter. The delivery check may GET the stable
manifest and cache whether to suggest an update. Upstream describes the
request as fixed and free of project or prompt data. Use
`ARCHIFY_UPDATE_CHECK_DISABLED=1` to suppress the request and state writes.
Keep optional brand lookup, external links, PR publication, and preview
outside the default workflow. Explicit preview starts a loopback server.
Review both the generated HTML and JSON for embedded source material or private
identifiers before sharing either.
[Update behavior](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/references/update-awareness.md)
· [Delivery and output contract](https://github.com/tt-a1i/archify/blob/v3.3.3/archify/references/delivery-contract.md)

## Review Guide

Review Guide has a standard skill and a small bundled script. The agent writes
ordered intentions and anchors to JSON Lines. The script reads
`git diff <base>...HEAD`, validates the guide structure and source anchors, and
writes a single Markdown file containing the change. It handles committed
branch changes. For a PR, GitHub CLI is optional and supplies the base or
checkout. The main flow needs Git and one of Node, Bun, or Deno and no
separate provider key. Guides carry a head commit for stale checks. Generating
a new guide for the same branch replaces the file.
[Versioned skill and script](https://github.com/monkey-hq/review-guide/tree/273fb86839a08bbae2ecc1a407ccc739608ddc5c)

Read the Markdown in an editor without a server. The optional loopback reader
provides a step view, source diff, question and answer exchange, and structured
review handoff. The hosted reader is another way to view the file, with live
handoff requiring the local server. Keep sensitive guides on your machine.
In the pinned implementation, one state file under the OS temporary directory
identifies the active reader, and serving another guide replaces the previous
reader. Multiple worktrees can hold guide files independently, while that
interactive session is shared by runs with the same temporary directory.
[Portable format and reader workflow](https://github.com/monkey-hq/review-guide/blob/273fb86839a08bbae2ecc1a407ccc739608ddc5c/README.md)
· [Loopback server and state implementation](https://github.com/monkey-hq/review-guide/blob/273fb86839a08bbae2ecc1a407ccc739608ddc5c/review-guide.mjs)

The review narrative stays useful after a Hunk session closes and can follow
logical implementation order. Hunk is better suited to questions at the lines
currently displayed and to comparing agent interpretations while you inspect
them. Review Guide's small public tree is a snapshot synced from another
project. There are no release artifacts and no explicit license for the
snapshot. Resume adoption when upstream makes the intended rights clear.
A Markdown walkthrough written directly by the agent covers the portable
deliverable in the meantime. Keep independent findings labeled and linked to
the original review report in either workflow.

## Validation record

- **Offline installer tests.** Stubbed Git and harnesses cover selection,
  revision and format changes, missing prerequisites, configuration preservation,
  and removal. Tests compare the entire Archify skill after transforming single-line
  and multiline frontmatter and exercise the failure path for layout drift. A
  direct fetch with client arguments fails before writes. A regular fetch runs
  Git and writes the packages without changing harness files or plugin state.
- **Actual package installation.** After review, Git downloaded the pinned
  tool packages directly from GitHub into two empty disposable homes. One used
  individual Archify installation and the other used the Codex-only group flag.
  Both installed Archify 3.3.3 with valid YAML, preserved upstream metadata,
  and the on-demand and private-output defaults.
- **Archify pin verification.** GitHub's file API and the local Git object both
  returned blob `fe65809c03a37e43d9c635ddb046fbfb60a7afb4`, with a one-line
  description. A clean installation with the original PR head `7a1540f90`
  reproduced the earlier successful test. Both installers produced identical
  skill bytes for the pin. The three-line fixture reproduced the matcher's
  failure before the fix. [Pinned Archify skill](https://github.com/tt-a1i/archify/blob/2e11f96b56e28ac7061cc82b4f9f7ba38bcbba4d/archify/SKILL.md)
- **Native registration.** Earlier disposable-home tests used real upstream
  packages from local Git mirrors. In Claude Code 2.1.332 and Codex 0.172.0,
  installed, listed, upgraded, and removed Floorplan. The upgrade went from
  0.10.0 to 0.11.0. All 61 files matched the release checksums. The fresh
  group install also listed Floorplan 0.11.0 as enabled in Codex.
- **Discovery.** Gemini CLI 0.45.1 and OpenCode 1.19.3 listed Hunk and Archify
  through `~/.agents/skills/` after the Codex-only install. Removing the Codex
  links removed shared discovery for both. The separate OpenCode Archify link
  remained visible. Pi routing and Antigravity exclusion have fixture coverage.
- **Floorplan.** Scanned a clean Agents-Grimoire checkout and a linked Python
  and JavaScript fixture worktree using unattended JSON. Built an ignored HTML
  map with hand-authored fixture architecture. Verified the map's worktree
  commit through `status.mjs`.
- **Hunk.** Verified the Linux x64 release checksum. Opened the fixture branch
  diff in the TUI. Read its revision and worktree identity over loopback,
  applied a line-anchored independent note, entered a human note in the TUI,
  retrieved it through the CLI, and replied. A second session loaded an
  external JSON sidecar and returned its author and line range. Selecting the
  primary checkout did not match the linked worktree's session.
- **Archify.** Ran `doctor` and passed the validation, delivery, artifact, and
  Chrome gates on the upstream sequence example using the fresh individual
  installation. An earlier source-linked tree verified three committed ranges
  in a test worktree. The renderer child process needed execution outside the
  session sandbox.
- **Review Guide.** Built and inspected a Markdown guide with a source anchor
  and a real committed patch from the fixture worktree. The documented
  [manual acceptance](human-oversight.md#manual-acceptance) includes the reader
  feedback exchange, which was outside the validation run.
- **Model-dependent coverage.** Model-generated descriptions, Floorplan Ask,
  the accuracy of agent-authored Archify diagrams, adherence to the adapted skill
  instructions, and full skill invocation across harnesses remain unverified. Pi
  was unavailable for a native discovery check. See the
  [manual acceptance steps](human-oversight.md#manual-acceptance).
