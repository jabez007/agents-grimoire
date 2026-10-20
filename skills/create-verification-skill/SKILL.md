---
name: create-verification-skill
description: Generate and prove a project-local skill for driving real UI, CLI, or service behavior. Use when the user requests a reusable application verification workflow.
disable-model-invocation: true
metadata:
  opencode/autoinvoke: "false"
  opencode/slash: "true"
  origin: pstack
---

# Create a verification skill

Build a reusable way to launch the real application, exercise a user-facing
feature, capture evidence, and clean up. Write for an agent arriving without
the current conversation.

This collection adapts Lauren Tan's
[verification generator](https://github.com/cursor/plugins/blob/88d47514b82e7c44f00f2b2a72ff6dd12158038c/pstack/skills/create-verification-skill/SKILL.md).
The retained notice is in `licenses/pstack.txt` in this collection.

## Find the project's existing controls

Read the run commands, tests, and relevant source before asking the user:

- What does a user touch: UI, CLI, service, library, or several of these?
- How does it reach a usable state, including authentication, migrations,
  and seed data? A listening port alone does not establish readiness.
- Which existing harness can drive it? Prefer the project's browser tests,
  CLI fixtures, HTTP clients, or other controls over a new tool.
- What observable result proves the feature, including persistence or other
  side effects? Name the action and the resulting state.
- Can separate runs use isolated ports, profiles, and data directories?

If a prerequisite prevents startup, report it precisely. The request to generate
a verification skill covers its directory and helpers; changes to application
code, dependency installation, or shared services need their own task authority.
Use existing installed tools whenever possible.

## Choose a discoverable destination

Use the project's established local skill directory. If there is no convention,
use the current client's documented project skill location and state the path
before writing. Keep the generated skill local to that project. Do not install
it globally or edit steering files merely to make it discoverable.

Name the directory `verify-<app>` and give its `SKILL.md` matching `name` and
`description` frontmatter. Include these sections with real commands and paths:

- **Launch:** Start an isolated instance, or prepare a fresh session for each
  short-lived CLI invocation. Include readiness, seed data, and teardown.
- **Doctor:** Give a read-only check for the source/build, owned instance,
  required state, and authentication. Run it before driving and after surprises.
- **Drive:** Use stable handles from this project, such as accessible names,
  command flags, prompt strings, or route paths. Exercise the public user path.
- **Evidence:** Capture commands or actions, stdout, stderr, exit codes, and
  resulting state as appropriate. Give evidence a directory outside disposable
  instance state. Scrub secrets before displaying or saving them.
- **Cleanup:** Remove only processes and scratch data the run created. Identify
  owned resources explicitly; avoid killing by process name. Preserve evidence.
- **Helpers:** Document each helper's invocation and make executable helpers
  executable. Reuse existing project helpers where they already do the job.

Check readiness through the application behavior or assertions appropriate to
the harness. For browser tests, prefer locator assertions over a blanket network
idle wait. For dry runs, observe files, network, and refs as relevant to establish
which side effects actually occur.

## Describe the features

Add `features/README.md` as an index and a recipe for each feature in the agreed
verification scope. Start with the useful paths found in the repo, not a fixed
number of invented features. Use the
[feature-map examples](references/feature-map-example/) for the shape.

Each recipe describes its preconditions, user entry points, exact drive commands,
observable result, and cleanup. Record missing preconditions in `Gotchas`.
An unreachable path remains unverified; another convenient entry point does not
prove it. Explain any external boundary replaced by a fixture or stub.

## Execute the generated instructions

Run launch, doctor, and one mapped feature, then cleanup. Confirm that the action
produced the expected state and that evidence still exists after cleanup.
After a failed iteration, clean up owned resources before retrying. Fix the
generated instructions or helpers within scope; report application defects.

Report the generated directory, feature proved, exact commands, results, and
unverified prerequisites. A stand-in environment proves only the steps it ran.
The feature map can be maintained with the project's normal review process;
no companion maintenance skill is required.
