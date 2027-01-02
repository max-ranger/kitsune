---
paths:
  - "**/*.test.*"
  - "**/*.spec.*"
  - "**/*_test.*"
  - "**/*Tests.cs"
  - "**/tests/**"
  - "**/test/**"
  - "**/__tests__/**"
  - "**/e2e/**"
---

# Tests worth keeping

The verify gate proves tests ran. These rules decide whether they were worth writing.

- Test behavior through the public interface at a seam; never private methods, internal collaborators or a side channel (a DB query where the interface would do). Code may change entirely; the tests should not.
- Not tautological: the expected value is a literal or a hand-checked fixture, never recomputed the way the code computes it.
- No horizontal slicing: one behavior, one test, one minimal implementation per cycle. Bulk tests written ahead verify imagined behavior.
- Mock only at system boundaries: external APIs, time and randomness, sometimes the database or file system. Never assert on the mock itself.
- No mock drift: a boundary mock returns, raises and writes only what the real dependency does. Take its behaviour from a recorded response, the dependency's docs or types, or a contract test, never from what the code under test expects.
- A time read back from a database is compared within the database's precision, never exactly with the clock value that was saved. Postgres keeps microseconds and the clock on Linux is finer, so an exact compare passes on macOS and fails in CI.
- Trivial code (constructors, getters, forwarding) earns no test; the first consumer-visible result that depends on it does.
- Before writing a test, answer the value bar in the plugin's `references/writing-good-tests.md`. Before finishing a test file, run the mutation check there: for each realistic mutation at least one test must fail.
