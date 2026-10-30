---
name: adr
description: Record an architecture or product decision as docs/decisions/NNNN-slug.md (MADR-lite). Use for "record this decision", "write an ADR", or whenever a choice is made that a future reader would question (technology, boundary, trade-off, reversal of an earlier decision).
user-invocable: false
---

# ADR

One decision, one file, immutable once accepted. A changed mind gets a new ADR that supersedes the old one.

Offer an ADR when all three hold: the choice is hard to reverse, a future reader would wonder why, and there was a real alternative. Easy to reverse gets reversed; not surprising needs no explanation; no alternative is "we did the obvious thing".

## Process

1. Search `docs/decisions/` for the same decision first. An accepted ADR that already says it: point to it and stop. One that this changes: supersede it (step 3), never write a duplicate. Then find the next number: highest `NNNN` + 1 (start at `0001`). Slug from the title, no date in the filename.
2. Write the file from the template below. Context and consequences matter more than the decision line; a reader must be able to disagree with reasons.
3. If this supersedes an earlier ADR, set that ADR's status to `superseded by NNNN` (that status line is the only edit an accepted ADR ever gets).
4. Link it from `docs/overview.md` only if it changes how the project is described there.
5. Reply with the file path and the decision line, nothing more.

## File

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
