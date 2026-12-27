---
title: projects
type: schema
tags:
- schema
entity: project
version: 1
schema:
  what?(array): string, what the project is and for whom
  state?(array): string, where it stands now
  convention?(array): string, a rule this project follows
  gotcha?(array): string, a trap in this project and its fix
  command?(array): string, a command worth knowing
  person?(array): string, who works on it and in which role
  next?(array): string, what comes next
settings:
  validation: warn
  frontmatter:
    tags(array): string
    repo?: string
    source?: string
permalink: brain/schema/projects
---

# Template: projects

One note per repo or product. It says what the thing is, where it stands and what to know before working on it. The session brief shows the note of the repo the session runs in.

## Note type

`project`, in `projects/<repo-folder-name>.md`. The file name is the repo's folder name, so the brief finds it. A product that spans repos names each repo in a `repo` frontmatter field or gets one note per repo.

## Observations

- `what`: what the project is and who it is for.
- `state`: where it stands now: released, in progress, paused, retired.
- `convention`: a rule the project follows, including the non-obvious structure (entry points, boundaries, data flow) and how it is operated.
- `gotcha`: a trap in this project, with its fix.
- `command`: a command worth knowing, with what it does.
- `person`: who works on it and in which role.
- `next`: what comes next.

## Create or update

- Create the note the first time a session works in a repo that has none.
- Update `state` and `next` in place when they change. A new value replaces the old line.
- The repo keeps only its agent guide, the specs of features in flight and, where it has an app to run, its verification skill in git. Everything else about it (what it is, its architecture, its state, its conventions, how it is operated) is in this note or in a decision, infrastructure or learnings note. Name a spec by its path and copy nothing from it.

## Example

```markdown
---
title: kitsune
type: project
tags: [claude-code, harness]
repo: kitsune
source: session 1a2b 2026-11-09
---

# kitsune

Max's agent OS for Claude Code: gates, skills, agents, the mod and the brain.

## Observations

- [what] Plugin and global config for Claude Code, one user, one machine (session 1a2b, 2026-11-09)
- [state] In daily use, the plugin loaded from the checkout on main (session 1a2b, 2026-11-09)
- [command] bash test.sh runs every suite, validate and shellcheck (session 1a2b, 2026-11-09)
- [gotcha] The plugin loads from the checkout, so the checked out branch is live in every session (session 1a2b, 2026-11-09)

## Relations

- uses [[Basic Memory]]
```