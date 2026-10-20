# Vulnerability categories

Use these categories to guide a review of the boundaries found in scope.
For every candidate, trace attacker control, existing defenses, and impact.
An API name or missing library is not enough to establish a vulnerability.

## Injection and output handling

Follow untrusted values into SQL, commands, templates, interpreters, XML parsers,
and browser output. Check the API's parameter-binding behavior and the encoding
required at the final output context. Values safely stored once can become an
injection source when interpolated into a later operation.

Query parameters usually represent values, not table or column names. For dynamic
identifiers, inspect how the application maps allowed inputs to known identifiers.
For commands, inspect the executable, argument boundaries, shell use, and option
parsing. An argument array prevents shell parsing but may still permit dangerous
options to the selected program.

For server-rendered HTML, inspect escaping, raw-output helpers, URL schemes,
and inline script contexts. A framework's default escaping does not establish
that every explicit bypass is safe or exploitable.

## Authentication and authorization

Trace the effective policy through route configuration, middleware, service code,
and storage. Confirm the caller's identity and authority over the requested
resource and action. A random identifier is not an ownership check.

Inspect session handling, token verification, account recovery, privilege changes,
and alternate entry points such as jobs or internal APIs. Determine how the
application verifies signature, issuer, audience, expiry, and permitted algorithms
where those claims apply to its token model.

For cookie-authenticated state changes, establish the browser request context and
the actual CSRF defenses. Account for framework checks, cookie attributes, and
origin validation rather than prescribing one control regardless of architecture.

## Files, network requests, and deserialization

For file access, resolve the path and verify containment using the filesystem's
path semantics. Account for symlinks, encoding, and races when the attacker can
influence them. A string-prefix test or basename transformation alone does not
prove that access remains within the authorized directory.

For outbound requests, inspect allowed destinations, redirects, DNS resolution,
and access to internal services or metadata. Confirm whether the attacker controls
the final destination after validation and redirection.

For deserialization, establish which types, constructors, parser features, and
resource limits the library permits. Check XML external entities and expansion
against the installed parser configuration. A data format alone does not imply
arbitrary code execution.

## Secrets, sensitive data, and cryptography

Follow credentials and personal data through logs, responses, artifacts, and
storage. Use the [shared secret guidance](../../security-best-practices/references/secret-scanning.md) to confirm exposure without
printing or exercising credentials.

Determine the security purpose of each cryptographic operation. Password storage,
integrity checking, encryption, and token generation need different primitives.
Check key management, nonce or IV requirements, authentication of ciphertext,
and the installed library's supported APIs. Prefer maintained implementations
and current authoritative guidance to a generic algorithm replacement table.

Evaluate transport and cookie settings for the actual deployment. A local HTTP
development setup does not establish a production TLS defect.

## Dependency vulnerabilities

Use the [dependency audit guidance](dependency-audit.md). Match resolved versions
to current advisories, record configuration requirements, and separate an affected
package from a confirmed reachable exploit. Package age alone is a maintenance
observation.

## Business logic and availability

Inspect resource ownership, state transitions, payment or quota calculations,
idempotency, and concurrency. Follow check-then-act behavior into transactions,
locks, constraints, and retries before claiming a race. Demonstrate the invariant
that simultaneous operations can violate.

For rate limits, allocation limits, and expensive operations, identify the attacker's
available input, required privileges, and practical resource impact. Check gateway,
service, and framework controls together. Missing rate-limit code in one handler
does not establish that the deployed operation is unbounded.
