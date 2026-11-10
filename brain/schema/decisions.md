---
title: decisions
type: schema
tags:
- schema
entity: decision
version: 1
schema:
  decision?(array): string, what was decided
  why?(array): string, the reason
  consequence?(array): string, what follows from it
  alternative?(array): string, what was considered and not taken
settings:
  validation: warn
  frontmatter:
    tags(array): string
    source?: string
permalink: brain/schema/decisions
---

# Template: decisions

Every decision Max took: about one repo, across repos or with no repo. A repo keeps no ADR files of its own; its decisions are notes here, and the `adr` skill writes them after Max approved the text.

## Note type

`decision`, in `decisions/<topic>.md`.

## Observations

- `decision`: what was decided.
- `why`: the reason.
- `consequence`: what follows from it, good and bad.
- `alternative`: an option that was considered and not taken, and why not.

## Create or update

- Only Max writes here, by hand or by approving a note's text in a session (the `adr` skill, from the main session). No hook and no subagent writes under `decisions/`.
- Update a note when Max changes the decision, and keep the old one as an `alternative` with the date it was dropped.
- Never record a guess about what Max would decide.

## Example

```markdown
---
title: Subscription only
type: decision
tags: [claude, cost]
---

# Subscription only

Every model call runs on the Claude Max subscription.

## Observations

- [decision] No API keys, every model call is a Claude Code session or a nested claude -p (Max, 2026-11-09)
- [why] One bill, and the subscription covers the volume (Max, 2026-11-09)
- [alternative] An API key for the background retain, dropped because it adds a second bill (Max, 2026-11-09)

## Relations

- applies_to [[kitsune]]
```