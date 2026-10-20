<!-- Adapted from Open Code Review v1.12.9 rule_docs/ts_js_tsx_jsx.md, Apache-2.0. Changed: kept only the framework-neutral rules, reworded them, and added the preamble from python.md. -->
> Favor precision over recall. Raise an issue only when you are confident it is a real defect, and stay silent when the surrounding context is unclear. A false alarm costs more reviewer trust than a missed minor issue. Treat security and correctness findings as blocking, and style or idiom suggestions as non-blocking.

#### Typos and spelling errors
- Misspelled variable, function, class, or property names
- Misspelled words in log or error messages that make them harder to read

#### Dead code
- Code that can never run, such as a branch whose condition is always false or code after a `return`
- Variables that are declared but never read
- Large blocks of commented-out code with no stated reason to keep them

#### Code quality
- **Duplicate code.** Flag repeated logic that could be one shared function.
- **Comments.** Complex business logic needs a comment that explains why. Don't ask for comments on obvious code.
- **Hardcoding.** Flag hardcoded business values such as URL paths, IDs, and business numbers.
- **Declarations.** Use `let` or `const`, never `var`.
- **Equality.** Use `===` and `!==`, never `==` and `!=`.
- **TypeScript types.** Avoid `any`. Where it's needed, a comment says why.
- **Null checks.** Check for `null` and `undefined` before accessing or destructuring a value that can be missing.
- **Ternaries.** Don't nest ternary expressions.

#### Async code
- **Error handling.** Async functions handle their errors. Callers get an error they can act on, not a swallowed exception or a raw stack trace.
- **async/await.** Prefer `async`/`await` to `.then()` chains. Don't nest callbacks.
- **Async in loops.** Run independent operations together with `Promise.all`. Run dependent operations in sequence.

#### Security
- **Escaping.** User input is escaped or sanitized before it reaches HTML, SQL, a shell command, or a file path.
- **Code injection.** Never use `eval()`, the `Function()` constructor, or the string forms of `setTimeout` and `setInterval`.
- **Secrets.** Flag API keys, tokens, and other sensitive data in code, logs, or responses.
- **Prototypes.** Never modify built-in prototypes such as `Array.prototype` or `Object.prototype`.
