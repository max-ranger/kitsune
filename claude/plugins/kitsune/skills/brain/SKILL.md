---
name: brain
description: Use when Max asks about his second brain or wants it cleaned up. "/kitsune:brain", "brain status", "what does the brain know about X", "search the brain", "consolidate learnings", "clean up the brain", "the brain says something wrong". Shows the state (notes per space, last retain), searches in words, or runs a consolidation pass over one space that merges duplicates and asks Max which line of a contradiction holds. Not for writing a single new fact (bm tool write or edit does that directly).
argument-hint: "[status | search <words> | consolidate <space>]"
---

# Brain

The brain is the Basic Memory project `brain` in the kitsune checkout's `brain/` folder. Spaces: `me`, `projects`, `decisions`, `infrastructure`, `people`, `learnings`, `sessions`, `tasks`. Every call names the project: `--project brain`. Notes change only through `bm tool write` and `bm tool edit` (or the brain MCP server), never through Write or Edit, which the brain guard denies.

Use what exists. The hooks already do the brief, the recall and the retain. Never reimplement them here, and never write a script for a one-off.

## Pick the mode from the argument

| Argument | Do |
|---|---|
| none or `status` | Status |
| `search <words>` | Search |
| `consolidate <space>` | Consolidate |
| anything else | Treat it as search words |

## Status

1. Read `brain/.kitsune/state.json` (`at`, `facts`, `ops`, `errors`, `notes`, `recent`). No file means no retain has run yet. Say so in one line.
2. Count the notes per space with `find brain/<space> -name '*.md' | wc -l`, since `state.json` is only as fresh as the last retain.
3. Read the last three lines of `brain/.kitsune/retain.log` and of `brain/.kitsune/brain.log` for errors.
4. Read `brain/.kitsune/repeats.json`: per note path, `n` is how often Max had to repeat a correction the note already held. A count is the whole part of a number `n` of 1 or more, as the brief reads it, so `1.9` is 1 and `0.5` is no count. Name up to five, the highest count first, each with its count. No file, or no entry with a count, is `Repeated: none`.

Answer in this shape and nothing more:

```
Notes: me 2, projects 9, decisions 3, infrastructure 5, people 1, learnings 14, sessions 20, tasks 2
Last retain: 12 minutes ago, 5 facts, 3 ops, 0 errors
Recent: 14:02 find_replace projects/kitsune.md, 14:02 append learnings/zsh-globs.md
Repeated: me/writing.md 3, me/profile.md 1
Problems: none
```

## Search

Run `bm tool search "<words>" --mode hybrid --json --page-size 10 --project brain`. List each hit as `title (path)` with its one or two lines that match. Read a note in full (`bm tool read <path> --project brain`) only when Max asks about one. No hits: say so and name the space it would belong in.

## Consolidate

One space per run, named by Max. `decisions` only when Max names it, since it holds his own decisions. Never `sessions`, which are a raw record.

1. List the notes: `bm tool list --project brain --json` filtered to the space, or `find brain/<space> -name '*.md'` for the paths.
2. Read each note with `bm tool read <path> --project brain --json`.
3. Judge the observations on Sonnet: spawn one Agent with `model: "sonnet"` per batch of about ten notes. Give it `prompts/retain-triage.md` from the kitsune plugin, the notes' paths and full bodies, and this task: treat each observation as a fact against its own note and the other notes of the batch, and return only the `{"verdicts":[...],"ops":[...],"contradictions":[...]}` JSON. `ops` holds duplicates (keep one, `find_replace` the others with empty content) and observations in the wrong note (append to the right note, remove from the wrong one). A verdict of `changes` or `ends` gives no op in this pass: two lines where one changed or ended the other are a contradiction, and Max settles it in step 5. A contradiction gets no op: it goes into `contradictions` as `{"a":{"path":"...","line":"..."},"b":{"path":"...","line":"..."}}`, both lines copied exactly. It returns JSON only and writes nothing.
4. Check every op before applying it: the path is one of the notes read, `find` is a line that exists in that note exactly and is contained in no other line of that note, no path under `decisions/` unless Max named it. Drop and list any op that fails the check. A `find_replace` from step 3 whose content is not empty is never applied in this pass: it moves to the contradictions list for Max, since duplicates and moves only ever remove a line with empty content.
5. Show Max each contradiction and ask which line holds: both lines with their notes, and the line with the newer date marked as the recommendation. The date is only a hint, since an imported note carries the date of the import. His pick becomes one op: the other line gets `find_replace` with empty content, or with the line he gives. It goes through the check of step 4. A contradiction he leaves open changes nothing.
6. Apply with `bm tool edit <path> --command find_replace --find-text "<old line>" --content "<new line>" --project brain` or `--command append`. One call per op.

Report as a table: note, what changed (merged, replaced, moved, removed, settled by Max), the old line, the new line. End with the count of ops applied and dropped. When nothing needed a change, say so in one line.

## Never

- Never delete a note or a folder. Removing an observation is a `find_replace` with empty content.
- Never edit a note's frontmatter `source`.
- Never copy a secret into a note. A note keeps where a secret lives, never the secret.
