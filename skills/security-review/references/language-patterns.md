# Language patterns

Read the section for the language in scope. These are investigation leads.
Check the installed framework version and its documented defaults before
reporting a finding. Trace attacker control and compensating controls across files.

## Java

For Spring applications, inspect the effective security filter chain and method
security. Follow route matchers and authorization rules to sensitive operations.
An exposed route is a finding only when its intended policy requires a restriction
that the effective configuration fails to enforce.

Investigate SQL assembled from untrusted strings, native deserialization of
untrusted objects, XML parser external-entity behavior, template evaluation,
process execution, and file paths derived from requests. Follow actual parser
configuration and parameter binding. For process execution, distinguish a shell
command from an argument array and check executable-specific option injection.

Inspect management endpoints, debug behavior, and sensitive response fields under
the target deployment profile. Configuration in an unused development profile
does not establish production exposure.

## PHP

Trace request values into SQL, `include` or `require`, `eval`, shell execution,
`unserialize`, file access, and redirects. Determine whether template rendering
escapes for the output context. Check framework middleware before assuming an
individual handler lacks authentication or CSRF protection.

For password handling, distinguish password verification from string equality.
Strict equality alone does not replace a password-hashing and verification API.
For dynamic variables or mass assignment, identify which security-relevant fields
an attacker can actually overwrite.

Inspect upload storage, executable file handling, and session configuration in
the target environment. Check symlinks and canonical path containment rather than
treating a string prefix or filename sanitization as complete traversal protection.

## Ruby

For Rails, trace untrusted strings into raw SQL, dynamic dispatch, rendering,
redirects, and deserialization. Check strong parameters and authorization at the
operation that changes a record. An ORM call is not proof that interpolated SQL
is safe.

Inspect calls to `eval`, `send`, YAML loading, and object deserialization in
context. Confirm whether the installed library permits construction of dangerous
types. For redirects, check framework defaults and explicit external-host options
before claiming an open redirect.

Review authentication, ownership checks, CSRF defenses, and escaping across routes,
controllers, jobs, and views. Include background jobs that consume user-supplied
payloads beyond the initial HTTP request.

## Rust

Review `unsafe` and foreign-function boundaries for documented invariants,
input-controlled lengths, lifetimes, aliasing, and ownership. An `unsafe` block
is not itself a vulnerability. Trace whether callers can violate its invariants.

Investigate input-controlled panics, allocations, recursion, and arithmetic when
they affect availability or authorization. Check panic strategy, request isolation,
build profile, and overflow settings before claiming an impact. An `unwrap` on
an internal invariant is not equivalent to a reachable denial of service.

Follow paths, commands, SQL, HTTP destinations, and deserialization limits as in
other languages. A Rust type system does not enforce application authorization.
Identify the actual library and configuration rather than treating all binary
or JSON deserialization as unsafe.

## Mixed-language applications

Use `security-best-practices` for Python, JavaScript/TypeScript, and Go components.
Trace authentication context, serialization, ownership, and validation through
language and service boundaries. Combine the findings and avoid duplicate reports
for the same exploit path.
