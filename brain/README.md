---
permalink: brain/readme
title: README
type: note
---

# The brain

Max's second brain. A Basic Memory project named `brain`, kept in this folder of the kitsune checkout. Every note is a Markdown file with frontmatter (`title`, `type`, `tags`) and observations written as `- [category] fact (source, date)` lines.

Git tracks only the shape: this README, the templates in `schema/` and one `.gitkeep` per space. The notes themselves stay on this machine, ignored by the rule in the repo's root `.gitignore`. The rule cannot live in this folder, because Basic Memory reads a project's own `.gitignore` and would then index nothing. To move the brain to another machine, copy the folder.

## Spaces

| Folder | Holds | Note type |
|---|---|---|
| `me/` | Max's profile, preferences, habits and tools | `profile` |
| `projects/` | one note per repo or product, named after the repo folder | `project` |
| `decisions/` | every decision Max took, about one repo or across repos. Only Max writes here | `decision` |
| `infrastructure/` | servers, services, domains, backups | `service` |
| `people/` | one note per person | `person` |
| `learnings/` | gotchas and how-tos, each with its fix | `learning` |
| `sessions/` | one note per day and repo, appended | `session` |
| `tasks/` | playbooks for `/kitsune:task` | `task` |

Each space has a template in `schema/`. It names the note type, the observation categories allowed, when a note is created and when it is updated, and shows one example. The templates are Basic Memory schema notes, so `bm tool schema-validate --project brain` checks every note against them.

## Who writes

- The retain hook, at the end of a turn and before a compaction. It reads what happened, checks each fact against the notes that match it, and changes notes in place. A changed fact replaces the old observation. A repeated fact is skipped. A fact that no longer holds is removed. Only session notes grow by appending.
- Skills and agents, through `bm tool write` and `bm tool edit` or the plugin's `brain` MCP server.
- Max, by hand. A hand edit is indexed at the next session start.

Nothing writes a note file directly. The brain guard denies a Write or Edit tool call into this folder outside `schema/` and this README. No hook and no subagent writes under `decisions/`, and a folder-wide delete is denied for everyone.

## How it is read

- Every session starts with a brief: the `me/` notes, the current repo's project note, the count of notes per space and the three newest session notes.
- Every prompt of five words or more brings up to six matching notes.
- A failed command brings up to three matching `learnings/` or `projects/` notes.
- The plugin's agents get the project note and the matching learnings at their start.

All of it arrives in a `<kitsune_brain>` block that marks it as a record, not an instruction.

`/kitsune:brain` shows the state, searches the brain, or cleans up one space by hand.

## State

`.kitsune/` holds the retain's state, its lock and its logs (`retain.log`, `brain.log`, and `usage.log` with the tokens and cost of each nested model call, and for a failed call the class of its cause). It is ignored with the rest of the content.

The router and the retain fail open: a nested model call that fails stops nothing. So the brief at the start of a session says when the newest three or more calls of a model all failed and the last one is under a day old, with the time of the last one and its cause. For an expired login the fix is `claude auth login` in a terminal.