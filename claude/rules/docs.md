---
paths:
  - "**/docs/**"
  - "**/AGENTS.md"
  - "**/CLAUDE.md"
  - "**/.claude/skills/verify-*/**"
---

# Project docs and the SDLC artifacts

One rule: knowledge lives in the brain (`rules/brain.md`), the knowledge of each repo included. A repo keeps in git only what agents and reviewers need next to the code:

```
AGENTS.md                the agent guide (`CLAUDE.md` is the single line `@AGENTS.md`): what the repo is and the load it is built for,
                         the commands, where the brain's notes are, the review policy (its Review section), conventions and gotchas
docs/
  specs/<feature>/       intent.md, spec.md, plan.md, rulings.md   (slug names, no dates)
  plans/                 plan-mode drafts (`plansDirectory`), gitignored scratch; the accepted plan is copied to specs/<feature>/plan.md
.claude/
  skills/verify-<app>/   where the repo has an app to run: its verification skill, which says how to start the app and
                         drive each feature the way a user does
```

A spec folder lives in the repo while its feature is in flight: the pipeline, the reviewer and the verifier read it next to the code, and the PR is reviewed against it. Once the feature's PR is merged, the retro imports what is still true into the brain (the project note, and the decisions through Max) and removes the folder in a docs PR, so `docs/specs/` holds only features in flight and `_template/`.

Everything else is a note in the brain. The repo's project note (`projects/<repo>.md`) holds what the repo is, its architecture, its state and its conventions. A decision is a note under `decisions/`, a service or host under `infrastructure/`, a how-to or a gotcha under `learnings/`, a recurring chore under `tasks/`. A session writes them through `bm tool write` and `bm tool edit`, never as a file in the repo. A file that code or CI reads (a parity list a test checks, a rule table, reference material the code cites) is a contract, not knowledge: it stays where the code finds it.

The agent guide sits in the repo root and is committed: `AGENTS.md` holds it, `CLAUDE.md` is the single line `@AGENTS.md`. One of each per repo, never in `.claude/` or a subfolder. Personal notes go in `CLAUDE.local.md`, which is ignored.

Scale by change size:
- **Fix / chore / tiny change**: no artifacts. Commit message + PR carry the record.
- **Feature-sized change** (more than ~half a day or touches a boundary): `/kitsune:feature`, one conversation with one round of decisions and one "go", writes intent, spec, plan and rulings together. Then build, verify, PR. The `intent` and `spec` skills stay for the model and the agents, off the menu. Each requirement in the spec is one testable statement: a clause that adds a case ("still", "except", "unless") gets its own number, so the plan names a test for it. A requirement that says what happens for one value of a choice (one kind, status or mode) has a requirement for each other value too, also when the answer is that nothing changes. For a feature with UI, the spec's Acceptance names each state to look at in the running app, the errors of failed calls included. The spec is approved before code. If the implementation departs from the spec or the plan, the file is updated in the same commit. When the change alters behaviour an older spec describes, that spec is updated in the same commit too: search `docs/specs/` and the brain for the old behaviour, starting with the specs the new one builds on and any ruling it reverses. `rulings.md` holds every decision made without Max: decision, why, cost if wrong. A spec or ruling never reverses a decision Max made, even when a later change makes it look wrong: build what he decided and name the cost in the PR, so he acts only if he changes his mind.
- **A decision that would surprise a future reader** (technology, boundary, trade-off): the `adr` skill. The decision is a note under the brain's `decisions/`, written once Max approved its text.

Data that must not enter git (tester data, customer documents, database dumps) lives in `~/Code/assets/test-data/<project>/` or `~/Code/backups/`, with a README that says why. A repo's own privacy rule beats this layout: a note that would break it stays outside git.

What never becomes a file in a repo: tickets, timelines, handoffs, session logs, and knowledge. `git log`, PRs and issues are the record, the brain holds the knowledge. The agent guide says what the repo is and the load it is built for, the project note says what is true now. History lives in git.

Cowork writes only under `docs/specs/` (intent, spec). It cannot read or write the brain: a decision it reaches is drafted in chat and Max records it. Claude Code implements. The handoff between them is the spec file, not a kickoff prompt.
