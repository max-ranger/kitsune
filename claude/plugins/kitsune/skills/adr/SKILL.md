---
name: adr
description: Record an architecture or product decision as a decision note in the brain (decisions/<slug>.md, MADR-lite). Use for "record this decision", "write an ADR", or whenever a choice is made that a future reader would question (technology, boundary, trade-off, reversal of an earlier decision).
user-invocable: false
---

# ADR

One decision, one note, immutable once accepted. A changed mind gets a new note that supersedes the old one.

Offer an ADR when all three hold: the choice is hard to reverse, a future reader would wonder why, and there was a real alternative. Easy to reverse gets reversed; not surprising needs no explanation; no alternative is "we did the obvious thing".

Where it goes: a decision is a note in the brain, `decisions/<slug>.md` in the Basic Memory project `brain`, whatever repo it is about (rule: `rules/docs.md`). No repo keeps decision files of its own.

## Process

1. Search first: `bm tool search "<words>" --project brain`. An accepted decision that already says it: point to it and stop. One that this changes: supersede it (step 4), never write a duplicate.
2. Draft the decision from the template below and show it to Max in chat. Context and consequences matter more than the decision line; a reader must be able to disagree with reasons. `decisions/` is Max's: nothing is written until he approves the text, and a subagent never writes there.
3. Write it from the main session, the body on stdin in the shape of `brain/schema/decisions.md`:
   `bm tool write --identifier decisions/<slug>.md --title "<Title>" --note-type decision --tags <two or three words> --project brain`.
   The slug comes from the title, lowercase words joined by hyphens, no date and no number.
4. If this supersedes an earlier decision, add a `superseded` line to that note: `bm tool edit decisions/<old>.md --command append --content "- [state] Superseded by [[<Title>]] (Max, <date>)" --project brain`. That line is the only edit an accepted decision ever gets.
5. Reply with the note's path and the decision line, nothing more.

## Template

Context, decision, consequences and alternatives, each sentence one observation line, each with `(Max, YYYY-MM-DD)`:

```markdown
# <Title, as a decision: "Use X for Y">

<one sentence: what was decided>

## Observations

- [decision] <one or two sentences, active voice>
- [why] <the forces: what problem, what constraints, what was tried or considered>
- [consequence] <what becomes easier>
- [consequence] <what becomes harder or is given up>
- [consequence] Door: <one-way | two-way>. Cost if wrong: <what it takes to undo>
- [alternative] <option>, not taken because <why>

## Relations

- applies_to [[<repo or project note>]]
```
