---
title: people
type: schema
tags:
- schema
entity: person
version: 1
schema:
  role?(array): string, who the person is to Max
  contact?(array): string, how to reach them
  preference?(array): string, how they like to work or be addressed
  context?(array): string, what to know before talking to them
settings:
  validation: warn
  frontmatter:
    tags(array): string
    source?: string
permalink: brain/schema/people
---

# Template: people

One note per person Max works with or writes to.

## Note type

`person`, in `people/<first-last>.md`.

## Observations

- `role`: who the person is to Max: client, colleague, friend.
- `contact`: how to reach them, as they asked to be reached.
- `preference`: how they like to work, be written to or be addressed.
- `context`: what to know before the next conversation.

## Create or update

- Create a note when a person comes up who matters beyond one session.
- Update `role` and `contact` in place when they change.
- Never record gossip, health or anything Max would not say to the person's face.

## Example

```markdown
---
title: Anna Berger
type: person
tags: [client]
source: session 5a6b 2026-11-03
---

# Anna Berger

Product owner at a client.

## Observations

- [role] Product owner for the booking app (session 5a6b, 2026-11-03)
- [preference] Wants a short status mail on Fridays (session 5a6b, 2026-11-03)

## Relations

- works_on [[booking-app]]
```