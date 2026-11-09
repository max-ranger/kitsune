---
title: learnings
type: schema
tags:
- schema
entity: learning
version: 1
schema:
  gotcha?(array): string, what goes wrong and when
  fix?(array): string, what fixed it
  how-to?(array): string, the steps that worked
  caveat?(array): string, where it does not hold
settings:
  validation: warn
  frontmatter:
    tags(array): string
    source?: string
permalink: brain/schema/learnings
---

# Template: learnings

Gotchas and how-tos that hold beyond one repo. A failing command brings up the matching learning, so the note names the error the way it appears.

## Note type

`learning`, in `learnings/<topic>.md`.

## Observations

- `gotcha`: what goes wrong and when, with the error text as it appears.
- `fix`: what fixed it.
- `how-to`: the steps that worked.
- `caveat`: where the learning does not hold.

## Create or update

- Create a note when a session hits a problem and finds the fix.
- Update the note when a better fix turns up. The better fix replaces the old line.
- Never record a guess that was not tried. A gotcha of one repo goes into its project note.

## Example

```markdown
---
title: Supabase pooler
type: learning
tags: [supabase, postgres]
source: session 9a0b 2026-10-12
---

# Supabase pooler

Prepared statements and the transaction pooler.

## Observations

- [gotcha] The transaction pooler on port 6543 fails with "prepared statement already exists" (session 9a0b, 2026-10-12)
- [fix] Run migrations against the session pooler on port 5432 (session 9a0b, 2026-10-12)

## Relations

- applies_to [[Supabase]]
```