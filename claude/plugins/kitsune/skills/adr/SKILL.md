---
name: adr
description: Record an architecture or product decision as a decision note in the brain (MADR-lite, decisions/<slug>.md), or in kitsune as docs/decisions/NNNN-slug.md. Use for "record this decision", "write an ADR", or whenever a choice is made that a future reader would question (technology, boundary, trade-off, reversal of an earlier decision).
user-invocable: false
---

# ADR

One decision, one note, immutable once accepted. A changed mind gets a new ADR that supersedes the old one.

Offer an ADR when all three hold: the choice is hard to reverse, a future reader would wonder why, and there was a real alternative. Easy to reverse gets reversed; not surprising needs no explanation; no alternative is "we did the obvious thing".

Where it goes: a decision is a note in the brain, `decisions/<slug>.md` in the Basic Memory project `brain`, whatever repo it is about (rule: `rules/docs.md`). Only kitsune keeps its ADRs as files, numbered under its `docs/decisions/`. A repo whose `docs/decisions/` still holds old files gets no new file there.

## Process

1. Search first: `bm tool search "<words>" --project brain`, and in kitsune `docs/decisions/` too. An accepted decision that already says it: point to it and stop. One that this changes: supersede it (step 4), never write a duplicate.
2. Draft the decision from the template below and show it to Max in chat. Context and consequences matter more than the decision line; a reader must be able to disagree with reasons. `decisions/` is Max's: nothing is written until he approves the text, and a subagent never writes there.
3. Write it. In the brain, from the main session, the body on stdin in the shape of `brain/schema/decisions.md` (a `# Title`, one sentence, `## Observations` with `decision`, `why`, `consequence` and `alternative` lines, each `(Max, YYYY-MM-DD)`, `## Relations` with `applies_to [[<repo>]]`):
   `bm tool write --identifier decisions/<slug>.md --title "<Title>" --note-type decision --tags <two or three words> --project brain`.
   In kitsune: `docs/decisions/NNNN-slug.md` from the file template below, next number = highest `NNNN` + 1, slug from the title, no date in the filename.
4. If this supersedes an earlier decision, set that one's status to `superseded by <slug or NNNN>`: `bm tool edit decisions/<old>.md --command find_replace ... --project brain`, or the status line of the kitsune file. That status line is the only edit an accepted decision ever gets.
5. In kitsune, link it from `docs/overview.md` only if it changes how the project is described there.
6. Reply with the note's path and the decision line, nothing more.

## Template

Context, decision, consequences and alternatives. In the brain each sentence is one observation line; in kitsune the file reads:

```markdown
# NNNN. <Title, as a decision: "Use X for Y">

Date: YYYY-MM-DD
Status: proposed | accepted | superseded by NNNN

## Context
<the forces: what problem, what constraints, what was tried or considered>

## Decision
<one or two sentences, active voice>

## Consequences
- <what becomes easier>
- <what becomes harder or is given up>
- <follow-ups this creates>
- Door: <one-way | two-way>; cost if wrong: <what it takes to undo>

## Alternatives considered
- <option> — why not
```
