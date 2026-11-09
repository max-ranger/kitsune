---
name: task
description: Use when Max hands over a mundane chore to do now or again and again. "/kitsune:task", "answer this mail", "reply to", "check the status of", "chase up", "follow up with", "file the invoices", "clear my inbox", "do the weekly X", "every Monday I". Finds the chore's playbook under tasks/ in the brain or drafts one, runs it with the connectors the session has, confirms every send, post, delete or payment in chat first, and writes the run's state back to the playbook. Not for code changes in a repo (do them, or feature for bigger work). Not for questions about the brain itself (brain).
argument-hint: "<what to do>"
---

# Task

A chore runs from a playbook: a `task` note under `tasks/` in the brain with its goal, inputs, steps, judgment rules and done signal. The template is `brain/schema/tasks.md` in the kitsune checkout. The playbook is what makes the second run cheaper than the first, so it is read before the first step and written back after the last.

The brain is reached through the `bm` CLI, every call with `--project brain`. Notes change only through `bm tool write` and `bm tool edit`. The brain guard denies Write and Edit on a brain file, so never try them.

## 1. Find the playbook

Run `bm tool search "<the chore in three to six words>" --mode hybrid --json --page-size 5 --project brain` and keep the hits whose path starts with `tasks/`. Match on title and tags.

| Search result | Do |
|---|---|
| One playbook fits | `bm tool read <path> --project brain`, then step 2 |
| Two fit | Take the closer title and name the other in one line. Ask only when the two would act differently |
| None fits | Draft one |

Draft from the ask and the conversation: goal, inputs, steps in order, judgment rules, done signal. Discover what can be looked up (the account, the folder, the repo) instead of asking for it. Show the whole draft in one message, then save it before the first step:

```bash
bm tool write --identifier tasks/<chore-slug>.md --title "<Title>" --note-type task \
  --tags <tag> --tags <tag> --metadata '{"unattended": false, "source": "task <date>"}' --project brain \
  --content "# <Title>

<One sentence on what the chore is.>

## Observations

- [goal] <what the chore achieves> (task, <date>)
- [input] <an account, a folder, a connector> (task, <date>)
- [step] <one step> (task, <date>)
- [rule] <a judgment rule> (task, <date>)
- [done-signal] <how to tell it is done> (task, <date>)"
```

`unattended` stays `false` unless Max says the chore may run without him.

## 2. Who runs it

| Playbook frontmatter | Do |
|---|---|
| `unattended: true` | Spawn the `kitsune:operator` agent with the playbook path and the ask. It stops before the first outward-facing step and reports. Show its proposed sends to Max as in step 3, then do step 4 |
| anything else | Run the steps yourself |

## 3. Run the steps

- Check the session's tools once at the start: MCP connectors (mail, calendar, chat, documents), `gh`, the shell. Never assume a connector the tool list does not show.
- A step whose connector is missing: name it in one line, such as "No mail connector in this session: steps 2 and 3 skipped". Go on with the steps that do not need it. Never work around it with a guess or a browser.
- Read-only steps (search, read, list, check a status) run without asking.
- Outward-facing steps need Max's yes in chat first: send, reply, post, comment, invite, share, delete, archive in bulk, pay, anything another person sees or that cannot be undone. Show the exact target and content first, then wait:

  ```
  To: anna@example.com
  Subject: Booking app, next steps
  Body:
  <the full text that will be sent>
  Send? yes / change / skip
  ```

  A yes covers the items shown with it and nothing else. A general "just do it" earlier in the conversation does not cover content Max has not seen. Several items of the same kind go in one numbered message, so one answer can approve, change or skip each.
- A rule from the playbook beats your own judgment. A case the rules do not cover: decide, say what you decided in one line, and record it in step 4.

## 4. Write back

After the last step, or when the run stops early:

1. Update the playbook in place: `bm tool edit tasks/<chore>.md --command find_replace --find-text "<the old [state] line>" --content "- [state] <where it stands> (task, <date>)" --project brain`. The same for `[last-run]` with `<date>, <what was done in a few words>`. A line that does not exist yet: `--command append`.
2. A better step or a new rule found during the run replaces the old line the same way, or is appended.
3. A learning that holds beyond this chore (a connector's quirk, a gotcha with its fix) goes to `learnings/`: search first with `bm tool search "<words>" --project brain`, append `- [gotcha|fix|how-to|caveat] <fact> (task, <date>)` to the matching note, else write a new `learning` note the way step 1 writes a playbook.

Never store a reply's full text, a password or a token in the brain. A note keeps where a secret lives, never the secret.

## Report

End with this and nothing more:

```
Done: <one line per item done>
Left: <one line per item not done, with the reason, or "nothing">
Missing: <connectors the playbook needs that this session lacks, or "none">
Playbook: tasks/<chore>.md, created | updated
```
