# Scan for secrets, then investigate exposure

Use this guidance when a requested review includes hardcoded credentials or secret
exposure. It applies across languages. Pattern matching belongs to a deterministic
scanner. The agent interprets its evidence and traces exposure that patterns miss.

## Choose the scanner and scope

Prefer the project's existing secret scanner and configuration. Check its version,
scan modes, redaction behavior, and exit codes. Keep detection local. Credential
validation, provider requests, and revocation are separate operations that need
explicit authorization. This also applies to scanners such as Betterleaks that
can offer those operations alongside detection.

Use a filesystem scan for the requested working-tree paths. Use a Git scan only
when history is included in the task or needed to establish a finding's exposure.
Name the repository and revision range before scanning history. A filesystem scan
does not cover deleted credentials in earlier commits. A Git patch scan does not
cover all uncommitted or untracked files. Match the mode to the requested evidence.

If no scanner is available, report the missing deterministic check and continue
with contextual review. Do not silently install a tool or report a clean secret
scan. Adding CI checks or hooks is a separate task unless already requested.

## Use Gitleaks when available

The collection provides a [Gitleaks runner](../scripts/scan-secrets.py) that invokes
an installed binary. It captures scanner output and returns JSON containing
finding locations and rule identifiers. It drops credential values, source
excerpts, descriptions, and arbitrary extra fields. It captures diagnostics
without forwarding their contents, since even error messages can contain secrets.
It creates no report file and never upgrades or installs the scanner.

Resolve the installed `security-best-practices` directory and assign it to
`secret_scan_skill_dir` before using these commands:

```bash
# Working tree, restricted to the requested directory or file.
python3 "$secret_scan_skill_dir/scripts/scan-secrets.py" \
  --mode dir --target /path/to/requested/scope

# Git history, restricted to an explicitly chosen revision range.
python3 "$secret_scan_skill_dir/scripts/scan-secrets.py" \
  --mode git --target /path/to/repository --revision BASE..HEAD
```

Git mode requires the repository root. It rejects a subtree rather than silently
scanning the whole repository. Omitting `--revision` in Git mode scans the scanner's
default local history, so do that only for an authorized history-wide review.
No history is fetched. Filesystem mode does not follow symlinks with the tested
Gitleaks version. Record the resulting coverage limits for the installed version.

The runner uses built-in rules unless an explicit configuration, a Gitleaks
configuration environment variable, or the target directory's `.gitleaks.toml`
selects a configuration. Pass `--config /path/to/existing/config.toml` when needed
to use the project's rules for a subtree or file scan. Existing ignore files and
inline suppressions remain effective. Pass `--baseline` only for an existing,
reviewed baseline that the task permits using. The runner never creates or changes
allowlists or baselines to make a finding disappear.

Exit `0` means the completed scan returned no candidates within its configured
coverage. Exit `1` means candidates need triage. Exit `2` means the tool is missing,
the scan failed, or the output could not be interpreted. Check the JSON status
and coverage fields, including scanner warnings, before describing the outcome.
Treat partial scans and unresolved warnings as coverage gaps. The runner reports
that skipped files and suppressed matches are not enumerated rather than inventing
coverage counts. For failures, check paths, installed tool help, and redacted
configuration without echoing raw scanner logs.

Record the scanner version, mode, target, revisions, configuration, baseline,
ignore sources, and known exclusions with the review evidence. For other scanners,
preserve the same distinction between findings, failures, and incomplete coverage.
Use redacted machine output or extract location fields before placing results in
the model's context. Avoid raw source excerpts and verbose scanner output.

Gitleaks behavior and options are documented in its
[usage guide](https://github.com/gitleaks/gitleaks#usage). This runner was exercised
with Gitleaks 8.30.1. Check compatibility when the installed version differs.
Gitleaks currently receives security patches only, while its maintainer develops
[Betterleaks](https://github.com/betterleaks/betterleaks). Reuse the project's tool
rather than switching scanners as part of an audit.

## Interpret findings and trace exposure

A scanner match is a candidate, not proof of a valid credential. Confirm whether
it is a credential, fixture, placeholder, public identifier, digest, or public
certificate. Establish who can access it, what capability it appears to grant,
and how the value enters authentication, signing, encryption, or a connection.
Use redacted context and references to the location rather than printing the value.
A public certificate alone is not a secret, but an accompanying private key is.

Check runtime data flows that pattern matching cannot establish. A credential
assembled at runtime may leak through logs, error responses, build artifacts,
or outbound requests without matching a static token rule. Trace those paths
and distinguish a committed value from an untracked local configuration file.
A filename, high entropy, or a scanner match alone does not establish exposure.

For a confirmed exposure, recommend revocation or rotation, source correction,
and investigation of affected artifacts or logs. Do not test a discovered
credential against its provider. A review alone does not authorize rotation,
account changes, or Git history rewriting. An authorized source fix does not
automatically authorize those operations either.
