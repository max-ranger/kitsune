---
title: tasks
type: schema
tags:
- schema
entity: task
version: 1
schema:
  goal?(array): string, what the chore achieves
  input?(array): string, what it needs
  step?(array): string, one step, in order
  rule?(array): string, a judgment rule
  done-signal?(array): string, how to tell it is done
  state?(array): string, where it stands
  last-run?(array): string, when it last ran and how it went
settings:
  validation: warn
  frontmatter:
    tags(array): string
    unattended?: boolean
    source?: string
permalink: brain/schema/tasks
---

# Template: tasks

Playbooks for `/kitsune:task`: mundane chores such as mail, replies and status checks. A playbook says what to do, and the task skill follows it.

## Note type

`task`, in `tasks/<chore>.md`. `unattended: true` in the frontmatter lets the operator agent run it.

## Observations

- `goal`: what the chore achieves.
- `input`: what it needs: an account, a folder, a connector.
- `step`: one step, in order.
- `rule`: a judgment rule, such as which mails to skip.
- `done-signal`: how to tell the chore is done.
- `state`: where it stands.
- `last-run`: when it last ran and how it went.

## Create or update

- The task skill creates the playbook the first time a chore is asked for, and shows it before the first step.
- Update `state` and `last-run` in place after every run. A better step replaces the old one.
- Never store a reply's full text or a secret in the playbook.

## Example

```markdown
---
title: Weekly invoices
type: task
tags: [mail, finance]
unattended: false
source: session 2c3d 2026-11-05
---

# Weekly invoices

Collect the week's invoices from mail and file them.

## Observations

- [goal] Every invoice of the week is in the accounting folder (session 2c3d, 2026-11-05)
- [step] Search mail for invoices received since the last run (session 2c3d, 2026-11-05)
- [step] Save each PDF to the accounting folder, named by date and sender (session 2c3d, 2026-11-05)
- [rule] Skip reminders for invoices already filed (session 2c3d, 2026-11-05)
- [done-signal] No unread mail with an invoice attachment is left (session 2c3d, 2026-11-05)
- [last-run] 2026-11-05, four invoices filed (session 2c3d, 2026-11-05)
```