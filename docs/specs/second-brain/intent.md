# Intent: The second brain, and Kitsune as the assistant around it

Status: ready
Author: Maximilian Ranger

## Problem

Knowledge is in four places and reaches no session on its own. Repo knowledge sits in each repo's `docs/`, cross-repo knowledge in the private `handbook` repo, 47 auto-memory files sit in seven `~/.claude/projects/*/memory/` folders, and taste sits in the global rules. A session gets the rules and a pointer to `docs/overview.md`, nothing else. What was decided last week in another repo, which CLI hangs without a token, how Max wants a reply worded: the model finds out again or never.

Two earlier attempts failed the same way. The Basic Memory vault of 2025 and the Obsidian setup were written to by agents and read by nobody: files accumulated, nothing updated the state they described, and nothing pushed them into a session. ADR 0002 read the low search count as proof the vault was useless and retired it. The count measured the missing push, not the value of the knowledge.

Kitsune itself stops at features. Skills sit unused because nothing routes a prompt to them. Mundane work (mail, replies, status checks) has no playbook and no memory. Setting up a machine takes three repos: kitsune for the harness, dotfiles for the packages, handbook for the knowledge.

## Proposed outcome

- One brain. Every note that is not a repo's own `docs/` lives in one Basic Memory project inside the kitsune checkout, as Markdown files that describe the current state of a thing: a project, a service, a person, a decision, a gotcha, a task. The handbook and the auto-memory files are imported into it and retired.
- Knowledge is pushed, not fetched. Every session starts with a brief from the brain. Every prompt pulls the notes that match it. A failing command pulls the gotcha that explains it. Subagents get the same brief. No session has to ask.
- The brain is written back by the machine. At the end of a turn, and before every compaction, a model reads what happened, extracts what is worth keeping, checks each fact against what the brain already holds, and updates the note in place: changed facts replace old ones, repeated facts are skipped, ended facts are removed. Only session notes append.
- Kitsune routes. A catalogue of every skill and agent exists, and a cheap classifier reads each substantial prompt against it and tells the model which skill to invoke first.
- Kitsune does chores. `/kitsune:task` works from playbooks in the brain, with the same gates and the same judgment as the feature pipeline, and writes back what it learned.
- Kitsune is the setup. One clone of kitsune plus one copy of the brain folder makes a new machine complete: packages, Claude configuration, plugin, Basic Memory, brain. The dotfiles repo and the handbook repo have nothing left to hold.
- The pane shows the brain is alive: notes per space, the last write-back and what it changed.
- Everything runs on this machine, on the Max subscription. No daemon, no server, no API key, no cron. The brain's content never enters git. Its shape does, so kitsune can be published without the knowledge.

## Affected users & systems

- Max, the only user.
- The `kitsune` plugin: new hooks (brief, recall, failure recall, subagent brief, retain, guard), new skills (`task`, `brain`), a new agent (`operator`), the catalogue, the mod's pane, the plugin's MCP server.
- The global `CLAUDE.md`, `rules/`, `settings.json`, the cowork and repo templates.
- The `handbook` repo (content imported, repo retired by Max), the `dotfiles` repo (setup files moved here, repo retired by Max), `~/.claude/projects/*/memory/` (imported, then left alone).
- Every repo that installs the plugin: the hooks fire there too, the brain brief names that repo's project note.
- ADR 0002 is superseded.

## Constraints

- Subscription only. Every model call is a Claude Code session or a nested `claude -p` on the same login.
- Nothing resident. No Postgres, no Docker, no daemon. Basic Memory runs in-process per call, its SQLite index is disposable.
- Portable. Kitsune clone plus brain folder copy equals a working machine. No path outside `~/Code/kitsune`, `~/.claude` and `~/.basic-memory` is written by the setup.
- The brain's content never enters git. Only its shape (README, schema, folders, ignore file) is committed.
- All brain writes go through Basic Memory. No hook writes a Markdown file by hand.
- Hooks are cheap and fail open. A hook that cannot reach the brain injects nothing and never blocks the session. Model calls happen only in the write-back and in the router, never in the brief or the recall.
- Nothing asks Max during the build. Decisions become rulings.
- Nothing leaves the machine except git pushes and the PR.
- Files for people follow `claude/rules/writing.md`.

## Open questions

- [ ] None blocking. The two repos are deleted by Max after he has checked the import, and the Windows half of the bootstrap is verified on the work PC, not here.
