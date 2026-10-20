---
name: security-review
description: Audit Java, PHP, Ruby, or Rust code for exploitable vulnerabilities when the user requests a security review. For Python, JavaScript/TypeScript, and Go reviews, use security-best-practices. Not for general debugging or routine implementation.
metadata:
  origin: github/awesome-copilot
---

# Security review

Review Java, PHP, Ruby, and Rust applications by tracing attacker-controlled
inputs across files to sensitive operations. Confirm the controls on each path
before reporting a vulnerability.

This collection adapts GitHub's
[security-review skill](https://github.com/github/awesome-copilot/blob/613efc8c21d9b3ce642dff361d17006cd9967e28/skills/security-review/SKILL.md).
The retained notice is in `licenses/github-awesome-copilot.txt` in this collection.

## Select the scope

Identify the requested paths, languages, frameworks, and deployment context.
Honor a named path or finding. For a project-wide audit, identify entry points,
trust boundaries, and sensitive assets before following relevant paths.

Use `security-best-practices` for Python, JavaScript/TypeScript, and Go. For a
mixed-language application, use each skill for its languages and trace shared
boundaries together. Combine the findings into one report. An explicit invocation
of this skill on a supported-only project routes to `security-best-practices`.
For other languages, state the reference coverage gap and consult authoritative
guidance rather than claiming this skill covers them.

A review reports findings and proposed fixes. A request to fix a finding
authorizes that scoped correction and its verification. Reuse that authority
without asking again. A review alone does not authorize patches, dependency
upgrades, credential rotation, history rewrites, or changes to live services.

## Gather evidence

Read only the references needed for the review:

- [Language patterns](references/language-patterns.md) for the detected language
  and framework. Patterns are investigation leads, not findings by themselves.
- [Dependency audit](references/dependency-audit.md) when the scope includes
  dependencies. Resolve exact versions and use current advisories.
- [Shared secret scanning](../security-best-practices/references/secret-scanning.md)
  when inspecting source, configuration, or deployment files for credentials.
  Use the project's deterministic scanner first, then investigate exposure paths.
- [Vulnerability categories](references/vuln-categories.md) for the trust boundaries
  and sensitive operations found in scope.

Use the project's available tools. Report missing tools, unavailable advisory
services, stale databases, and unresolved versions as coverage limits. Installing
packages or changing project configuration requires task authority beyond an audit.

## Trace and verify findings

Follow untrusted input from entry points through validation, authorization,
transformations, and storage to the sensitive operation. Check callers,
middleware, framework defaults, and deployment controls across files. Distinguish
a reachable exploit from an API that merely looks dangerous.

For every candidate, establish attacker control, the required preconditions,
the failed control, and the resulting impact. Re-read the full path to look for
mitigations. Use a focused local reproduction with disposable fixtures when it
can resolve uncertainty within the task's permissions. Live exploitation and
requests that affect shared systems need separate authorization.

Assign severity from demonstrated impact and reachability. Record confidence
separately. Mark unresolved candidates as unverified with the missing evidence.
Package age, an `unsafe` block, or a missing library is not itself a vulnerability.

## Report or fix

Use the [report guidance](references/report-format.md) for findings, advisory
evidence, and coverage limits. Return the report in conversation unless the user
requests a file or invokes this skill by name. For a named invocation, honor a
requested path or use `security_review_report.md`.

For requested fixes, make the smallest correction that closes the verified path.
Preserve intended behavior and run the relevant regression checks. Describe
remaining uncertainty and any operational remediation that was not authorized.
