---
title: me
type: schema
tags:
- schema
entity: profile
version: 1
schema:
  preference?(array): string, how Max wants things done
  habit?(array): string, what Max does again and again
  context?(array): string, facts about Max's work and life that explain a choice
  tool?(array): string, a tool Max uses and how
settings:
  validation: warn
  frontmatter:
    tags(array): string
    source?: string
permalink: brain/schema/me
---

# Template: me

Notes about Max himself: how he works, what he prefers and which tools he uses. Every session's brief carries these notes up to its budget: first the notes Max had to repeat a correction for, the most repeated first, then the newest. Keep them short, so more of them fit.

## Note type

`profile`, in `me/<topic>.md`, for example `me/profile.md`, `me/writing.md`, `me/tools.md`. Keep to a handful of notes.

## Observations

- `preference`: a way Max wants something done, with the reason when he gave one.
- `habit`: something Max does again and again.
- `context`: a fact about Max's work or life that explains his choices.
- `tool`: a tool, app or service Max uses, and how.

## Create or update

- Create a note only for a new topic that fits none of the existing notes.
- Update when Max states a preference, corrects the model, or a tool changes. A new preference on the same point replaces the old line.
- Never record a passing mood or a one-time choice.

## Example

```markdown
---
title: Writing
type: profile
tags: [writing, style]
---

# Writing

How Max wants text written, in chat and outside it.

## Observations

- [preference] Plain words and short sentences, one idea per sentence (session 1a2b, 2026-11-09)
- [preference] No semicolons or em dashes in text other people read (Max, 2026-10-01)
- [tool] Drafts long texts in Obsidian, then pastes them (session 7c8d, 2026-11-02)

## Relations

- relates_to [[Profile]]
```