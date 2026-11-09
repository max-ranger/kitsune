# 0027. Repo knowledge moves into the brain; a repo keeps its agent guide, its specs and its review policy

Date: 2026-11-10
Status: accepted. Supersedes the knowledge rule of 0026.

## Context
ADR 0026 kept one half of ADR 0002: a fact that describes one repo stays in that repo's `docs/` (overview, architecture, ADRs, runbooks, topical docs), and only the rest goes to the brain. Two days of use showed the seam in the wrong place.

A session got the brain's project note and a pointer to `docs/overview.md`, and the two described the same repo from two sides. The retain writes what a session learned about a repo into the brain, while the rule told the session to write it into `docs/`. The result was the drift 0026 set out to end: argos had an `overview.md` with 60 lines of state, cerberus a `vision.md`, a `tech-stack.md` and 20 ADRs plus 19 copies of the template's, pegasus 50 ADRs, many of them session logs, ranger-infra ten runbooks that its alert mails point at. None of it reached a session in another repo, and a session in the repo had to read it on its own.

The brain already has a space for each kind: a project note per repo (`projects/<repo>.md`, what it is, its state, its conventions), `decisions/`, `infrastructure/`, `learnings/`, `tasks/`. The import exists. What was missing was the decision to use them for the repos' own knowledge.

What a repo cannot give up: the agent guide (commands and conventions an agent needs in place, read by every harness), the specs of features in flight (the pipeline's contract, reviewed with the code), the review policy, and any file code or CI reads (a parity list a test checks, a rule table, reference material the code cites).

## Decision
Knowledge lives in the brain, the knowledge of each repo included. A repo keeps in git only `AGENTS.md` (with `CLAUDE.md` as `@AGENTS.md`), `docs/overview.md` as a short pointer (what the repo is, the load it is built for, where the brain's notes are, where the specs are), `docs/specs/<feature>/` and `docs/review.md`. Its `overview.md`, `architecture.md`, `decisions/`, runbooks and topical docs are imported into the brain by `brain-import.sh` and removed from the repo. A file code or CI reads stays where the code finds it.

A new decision about a repo is a note under the brain's `decisions/`, written by the `adr` skill from the main session once Max approved its text. Cowork, which cannot read the brain, writes only specs; a decision it reaches is a draft in the chat that Max records.

Kitsune's own `docs/` (overview, architecture, these ADRs, the specs) is not moved by this decision. It describes the harness that holds the brain, and a reader without the brain must still find how the machine is set up. Moving it is a separate decision.

## Consequences
- A session in any repo gets that repo's knowledge the way it gets everything else: pushed by the hooks, updated in place by the retain.
- The ten repos lose their `docs/` knowledge in one PR each. Git history keeps the files. The brain's `source` frontmatter names where each note came from.
- Cloud sessions and Cowork see a pointer and the specs, not the architecture or the decisions. 0026 accepted this cost for cross-repo knowledge; it now covers the repo's own.
- The brain's `decisions/` holds every decision, so its template and the `adr` skill change: a repo decision is a note there, not a file. Subagents and hooks still never write it.
- The import prompt keeps every fact of a document and never points back at the repo's `docs/`, because that file is about to be removed.
- A file CI or code reads (`docs/client-parity.md` in the template products, `docs/voice/parse_rules.md` in pegasus, `docs/invariants.md` in ranger-infra, the regulation PDFs in argos) stays and is a contract, not knowledge.
- Door: two-way. Cost if wrong: the notes are Markdown with a `source` path each; writing them back into a repo is a copy, and git history has the originals.

## Alternatives considered
- Keep ADRs in the repos (the decision next to the code it binds). The hooks would still not push them into other sessions, and a decision about one repo is read from others all the time (the template's decisions bind three products).
- Move the specs too. The pipeline, the verifier and the reviewer read `docs/specs/<feature>/` next to the code they check, and a spec is reviewed with its PR. A spec in the brain would need those to read the brain and would leave the PR without its contract.
- Keep 0026 as it was. Two homes for the same facts, and the drift it set out to end.
