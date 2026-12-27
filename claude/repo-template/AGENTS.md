# AGENTS.md

> Agent guide for this repo: fill the placeholders, delete what doesn't apply. `CLAUDE.md` only
> imports this file, so edit here. Keep it to what an agent can't infer from the code;
> architecture and decisions live in the brain, per-stack conventions come from the global rules.
> The Review section is the review policy `/code-review` and the verifier follow.
> When a correction reveals a project rule, record it here.

## Project

<!-- One paragraph: what this repo is, who it serves, anything non-obvious. -->

**Load:** <who runs it and how many at once: one person running a script, or N users and M processes. Reviews judge scale against this line.>

## Commands

<!-- Copy-paste-ready: dev, build, test, lint. Exact commands. The verify gate expects `test`. -->

## Architecture

<!-- One line here only if an entry point is non-obvious. The structure itself is in the brain's project note. -->

## Knowledge

Knowledge lives in the brain, the Basic Memory project `brain` in the kitsune checkout: the kitsune hooks bring the project note into the session, more comes from `bm tool search`, and new facts go there through `bm tool write` and `bm tool edit`. This repo keeps only `AGENTS.md`, `docs/specs/<feature>/` for features in flight and, once it has an app to run, its verification skill under `.claude/skills/verify-<app>/`. Nothing else is written under `docs/`.

## Review

What `/code-review`, the verifier agent and a human reviewer check on every change in this repo.
Findings are **Blocking** (must fix before merge) or **Nit**. A nit that is small and makes the feature more complete,
or its UI and UX better, is fixed in the same PR too. Only a nit that is a task of its own leaves, named in the PR.

### Passes

1. **Correctness against the spec**: every requirement in `docs/specs/<feature>/spec.md` is met. Departures from `plan.md` are reflected in the plan.
2. **Bugs**: edge cases, error paths, concurrency, resource handling.
3. **Security**: untrusted input validated at the trust boundary, authz on every entry point, no secrets, no injection.
4. **Simplicity**: the simplicity ladder was climbed. No speculative abstraction, no drive-by refactor, no new dependency for one call. A `ranger: shortcut` marker that names its limit is a decision, not a finding, unless the expected load already crosses it.
5. **Load**: judged against the Load line above: check-then-write races, work every process repeats, lists that only grow, a query per item. The review says which load it assumed.
6. **Tests**: new behavior has tests that fail without the change, and existing tests pass.
7. **Docs**: `spec.md` and `plan.md` reflect the change. A change to the architecture or a decision reaches the brain (the project note or a decision note), never a new file under `docs/`. In a pipeline run the retro writes the project note after the merge, so that run's review does not check it.

### Exclusions

- Formatting (the formatter owns it), import order (lint owns it).
- <project-specific exclusions>

### Blocking by default

- Data loss or migration without rollback path
- Auth / permission changes without a test
- <project-specific>

## Conventions & Gotchas

- Never add `Co-Authored-By` lines to commits.
<!-- Project quirks: required env vars, flaky areas, things that bit you before. -->
