# Dependency audit

Resolve the package identity, ecosystem, and exact installed or locked version
before checking advisories. Include transitive dependencies when the resolved
graph is available. A manifest range alone does not establish the deployed version.
For Java, account for managed versions, transitive resolution, and bundled or
shaded libraries. State when the deployed artifact cannot be inspected.

## Use current advisory evidence

Prefer the project's existing audit command and configuration. Check its installed
version and help before choosing flags. Where the tools are already available,
these commands audit existing lockfiles without upgrading dependencies:

| Ecosystem | Audit source or command |
| :--- | :--- |
| Java | The project's configured dependency scanner and resolved Maven or Gradle graph. Match Maven coordinates against current vendor advisories or [OSV](https://google.github.io/osv.dev/post-v1-query/). |
| PHP | [`composer audit --locked --format=json`](https://getcomposer.org/doc/03-cli.md#audit) checks `composer.lock`. |
| Ruby | [`bundle-audit check --update --format json`](https://github.com/rubysec/bundler-audit) checks `Gemfile.lock` using an updated advisory database. |
| Rust | [`cargo audit`](https://github.com/RustSec/rustsec/tree/main/cargo-audit) checks `Cargo.lock` against RustSec advisories. |

Advisory tools may refresh a local database or contact an advisory service.
Respect the environment's network permissions. Without network access, identify
the cached database revision and date where available, and report its limits.
If a tool or lockfile is missing, inspect available resolution evidence and query
authoritative advisories for known exact versions. Leave unresolved versions
explicit. Do not install scanners, generate new lockfiles, run automatic fixes,
or upgrade packages as part of an audit alone.

## Verify each advisory match

Record the package, resolved version, advisory identifier and URL, affected range,
fixed range if available, and when the source was checked. Follow a database entry
to the vendor advisory when needed to confirm affected configurations or disputed
claims. Explain whether the relevant component or feature is reachable in this
application. Keep a confirmed affected dependency distinct from a demonstrated
application exploit.

Treat abandoned packages and outdated versions as maintenance observations unless
a separate exploit or advisory establishes a vulnerability. Inspect ignored
advisories and exclusions and include them in coverage limits.

A version fixed for one advisory can be affected by another. Recommend a candidate
upgrade only after checking current applicable advisories and compatibility.
Report "no advisories returned for these versions from this source on this date"
when that is the evidence. A historical minimum version is not a safety guarantee.
