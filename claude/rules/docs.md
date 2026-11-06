# Project docs and the SDLC artifacts

Knowledge lives in git, next to the code it describes. One rule: *describes one repo → that repo's `docs/`; spans repos or has no repo → the `handbook` repo.* No external memory tool.

```
docs/
  overview.md            hub: what, for whom, state of play, where things are
  architecture.md        the non-obvious structure (entry points, boundaries, data flow)
  decisions/NNNN-slug.md ADRs, numbered, immutable once accepted (supersede, don't edit)
  specs/<feature>/       intent.md, spec.md, plan.md, rulings.md   (slug names, no dates)
  plans/                 plan-mode drafts (`plansDirectory`), gitignored scratch; the accepted plan is copied to specs/<feature>/plan.md
  review.md              the review policy /code-review and the verifier follow
```

The agent guide sits in the repo root and is committed: `AGENTS.md` holds it, `CLAUDE.md` is the single line `@AGENTS.md`. One of each per repo, never in `.claude/` or a subfolder. Personal notes go in `CLAUDE.local.md`, which is ignored.

Scale by change size:
- **Fix / chore / tiny change**: no artifacts. Commit message + PR carry the record.
- **Feature-sized change** (more than ~half a day or touches a boundary): `/kitsune:feature`, one conversation with one round of decisions and one "go", writes intent, spec, plan and rulings together. Then build, verify, PR. The `intent` and `spec` skills stay for the model and the agents, off the menu. Each requirement in the spec is one testable statement: a clause that adds a case ("still", "except", "unless") gets its own number, so the plan names a test for it. The spec is approved before code; if the implementation departs from the spec or the plan, the file is updated in the same commit. When the change alters behaviour an older spec describes, that spec is updated in the same commit too: search `docs/specs/` for the old behaviour, starting with the specs the new one builds on and any ruling it reverses. `rulings.md` holds every decision made without Max: decision, why, cost if wrong. A spec or ruling never reverses a decision Max made, even when a later change makes it look wrong: build what he decided and name the cost in the PR, so he acts only if he changes his mind.
- **A decision that would surprise a future reader** (technology, boundary, trade-off): the `adr` skill.

Topical docs sit next to these when a repo needs them: `tech-stack.md`, `product-brief.md`, `design/`, `architecture/<component>.md`, `runbooks/`.

Data that must not enter git (tester data, customer documents, database dumps) lives in `~/Code/assets/test-data/<project>/` or `~/Code/backups/`, with a README that says why. A repo's own privacy rule beats this layout: a note that would break it stays outside git.

What never becomes a file: tickets, timelines, handoffs, session logs. `git log`, PRs and issues are that record. Hubs describe what is true now; history lives in git.

Cowork writes only under `docs/` (intent, spec, decisions); Claude Code implements. The handoff between them is the spec file, not a kickoff prompt.
