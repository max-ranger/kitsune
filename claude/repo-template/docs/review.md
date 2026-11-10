# Review policy

What `/code-review`, the verifier agent and a human reviewer check on every change in this repo.
Findings are **Blocking** (must fix before merge) or **Nit** (optional).

## Passes

1. **Correctness against the spec** — every requirement in `docs/specs/<feature>/spec.md` is met; departures from `plan.md` are reflected in the plan.
2. **Bugs** — edge cases, error paths, concurrency, resource handling.
3. **Security** — untrusted input validated at the trust boundary, authz on every entry point, no secrets, no injection.
4. **Simplicity** — the simplicity ladder was climbed; no speculative abstraction, no drive-by refactor, no new dependency for one call. A `ranger: shortcut` marker that names its limit is a decision, not a finding, unless the expected load already crosses it.
5. **Load** — judged against the load the repo declares (one person running a script, or many users and processes at once): check-then-write races, work every process repeats, lists that only grow, a query per item. The review says which load it assumed.
6. **Tests** — new behavior has tests that fail without the change; existing tests pass.
7. **Docs** — `spec.md` and `plan.md` reflect the change. A change to the architecture or a decision reaches the brain (the project note or a decision note), never a new file under `docs/`.

## Exclusions

- Formatting (the formatter owns it), import order (lint owns it).
- <project-specific exclusions>

## Blocking by default

- Data loss or migration without rollback path
- Auth / permission changes without a test
- <project-specific>
