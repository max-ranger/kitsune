---
title: sessions
type: schema
tags:
- schema
entity: session
version: 1
schema:
  worked-on?(array): string, what the session worked on
  decided?(array): string, what was decided
  proposed?(array): string, what the assistant proposed and Max has not confirmed
  open?(array): string, what was left open
  learned?(array): string, what was learned
settings:
  validation: warn
  frontmatter:
    tags(array): string
    source?: string
permalink: brain/schema/sessions
---

# Template: sessions

One note per day and repo: what was worked on, decided, left open and learned. These are the only notes that grow by appending. The brief shows the three newest.

## Note type

`session`, in `sessions/<YYYY-MM-DD>-<repo>.md`.

## Observations

- `worked-on`: what the session worked on.
- `decided`: what was decided, with the reason in a few words. Only what Max decided or confirmed.
- `proposed`: what the assistant suggested, recommended or concluded and Max has not confirmed. It reaches its own note only once he confirms it.
- `open`: what was left open.
- `learned`: what was learned, when it is not worth a `learnings/` note of its own.

## Create or update

- The retain creates the note on the first run of the day in a repo, and appends a block per run after that.
- Lasting facts go to their own space as well. The session note is the raw record.
- Never edit an older block.

## Example

```markdown
---
title: 2026-11-09 kitsune
type: session
tags: [session, kitsune]
source: session 1a2b 2026-11-09
---

# 2026-11-09 kitsune

Sessions in kitsune on 2026-11-09.

## 14:20 session 1a2b

- [worked-on] Phase 1 of the second brain (session 1a2b, 2026-11-09)
- [decided] The brief reads files and calls no model (session 1a2b, 2026-11-09)
- [proposed] The router could run on Haiku (session 1a2b, 2026-11-09)
- [open] The router, phase 2 (session 1a2b, 2026-11-09)
```