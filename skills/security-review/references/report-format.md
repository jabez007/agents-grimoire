# Security report guidance

Lead with confirmed findings in severity order. Scale the report to the scope.
A focused review can fit in a few paragraphs. Use a findings table when it helps
compare several issues. Separate unverified candidates from confirmed findings.

For each finding, include:

- A stable identifier, severity, and confidence.
- The affected file and line, or resolved package and version.
- Attacker control, required conditions, the failed control, and impact.
- The observed data flow or reproduction, including any relevant mitigation.
- A targeted correction and the check that would verify it.

For dependencies, include the advisory URL, affected and fixed ranges, source
check date, and relevant configuration. Describe candidate versions using current
advisory evidence rather than a saved list of safe versions.

For exposed secrets, report a redacted marker and location. Do not reproduce
credentials in excerpts, commands, logs, or the report. Recommend rotation and
exposure review without using the credential to test whether it is live.
Credential rotation and Git history rewriting need explicit task authority.

State the paths, languages, frameworks, dependency sources, and runtime checks
actually reviewed. Include ignored advisories, missing tools, unavailable services,
and untested deployment assumptions. If no findings are confirmed, say "No
confirmed vulnerabilities found in the reviewed scope" and retain these limits.
Do not imply that an untested codebase is secure.

For a review, describe proposed patches without claiming they were applied.
For an authorized fix, report the actual changes and verification results.
Use one combined report for mixed-language reviews and identify any coverage gaps.
Create a report file only under the file rules in `SKILL.md`.
