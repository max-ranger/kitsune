---
title: infrastructure
type: schema
tags:
- schema
entity: service
version: 1
schema:
  what?(array): string, what the service is
  where?(array): string, host, region, URL or account
  how?(array): string, how it is set up or reached
  credential-location?(array): string, where the secret lives, never the secret
  runbook?(array): string, steps for a routine job or an outage
  state?(array): string, running, paused, retired
settings:
  validation: warn
  frontmatter:
    tags(array): string
    source?: string
permalink: brain/schema/infrastructure
---

# Template: infrastructure

Servers, hosted services, domains and backups. One note per thing that runs somewhere.

## Note type

`service`, in `infrastructure/<name>.md`.

## Observations

- `what`: what the service is and what depends on it.
- `where`: host, region, URL or account. Literal values are copied exactly.
- `how`: how it is set up or reached.
- `credential-location`: where the secret is kept (a SOPS file, a password manager entry). Never the secret itself.
- `runbook`: the steps for a routine job or an outage.
- `state`: running, paused or retired, with the date.

## Create or update

- Create a note when a session sets up or first touches a service that has none.
- Update `where`, `how` and `state` in place when they change.
- Never write a password, token or key into a note.

## Example

```markdown
---
title: Shared Postgres
type: service
tags: [database, hetzner]
source: session 3e4f 2026-10-20
---

# Shared Postgres

The Postgres instance the small apps share.

## Observations

- [where] Container ranger-postgres on the docker context ranger (session 3e4f, 2026-10-20)
- [credential-location] Admin password in the infra SOPS file (session 3e4f, 2026-10-20)
- [runbook] Restore with pg_restore from the nightly dump in the backup bucket (session 3e4f, 2026-10-20)
- [state] Running (session 3e4f, 2026-10-20)

## Relations

- hosts [[retro-club]]
```