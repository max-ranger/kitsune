---
permalink: brain/schema/readme
title: README
type: note
---

# Templates

One template per space. Each file is a Basic Memory schema note: its frontmatter names the note type (`entity`) and the observation categories that type allows (`schema`), and its body says when a note of this kind is created, when it is updated, and shows one example.

The retain and the import read these files to learn the shape of a note. `bm tool schema-validate --project brain` checks every note against its template.

Rules that hold in every space:

- A note describes the current state of one thing. A changed fact replaces its old observation, a fact that no longer holds is removed, a repeated fact is not added again. Only `sessions/` notes append.
- Every observation is one line: `- [category] fact (source, date)`. The source is `session <id>`, a file path, or `Max`.
- Relations are lines like `- uses [[Basic Memory]]` under `## Relations`.
- Frontmatter has `title`, `type` and `tags`, and `source` when the note was written by the retain or the import.
- File names are lowercase words joined by hyphens.