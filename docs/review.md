# Review policy

What `/code-review`, the verifier agent and a human reviewer check on every change in this repo.
Findings are **Blocking** (must fix before merge) or **Nit** (optional).

## Passes

1. **Hook scripts**: `shellcheck -S warning` clean. Every PreToolUse decision is JSON on stdout with `exit 0`. An `exit 2` discards the JSON.
2. **Gates**: each gate has a pass path and a deny path exercised with synthetic input in a temp git repo (`tests/`). A changed gate changes its test.
3. **Plugin**: `claude plugin validate` passes for the plugin and for the marketplace.
4. **Correctness against the spec**: every requirement in `docs/specs/<feature>/spec.md` is met. Departures from `plan.md` are reflected in the plan.
5. **Simplicity**: the ladder was climbed. No speculative abstraction, no drive-by refactor, no new dependency for one call.
6. **Agents and skills**: a new or changed skill was checked against `references/writing-for-baseline-delta.md`. The description decides whether it ever loads.
7. **Docs**: `spec.md` and `plan.md` reflect the change. A change to a boundary or a decision reaches the brain (the project note or a decision note), never a new file under `docs/`. The README reflects an install or usage change.

## Exclusions

- Formatting. Vendored text under `references/` is reviewed at sync time, not per change.

## Blocking by default

- A hook that can block without printing a reason.
- A Stop hook without a bound.
- A gate that accepts a bypass or evidence the agent can produce on its own.
- Secrets or machine-local paths in tracked files.
- A mod hook that approves what a deny gate refused.
- A brain hook that can block a session: every `brain-*.sh` but the guard exits 0 on every path and prints nothing or one well-formed injection.
- A hook or script that writes a note file in `brain/` by hand instead of through `bm tool write` or `bm tool edit`.
- A nested model call without `KITSUNE_INNER=1` and `--setting-sources ""`.
