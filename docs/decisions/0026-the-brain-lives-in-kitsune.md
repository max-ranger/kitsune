# 0026. The brain lives in kitsune, and knowledge is pushed into every session

Date: 2026-11-09
Status: accepted. Supersedes 0002. The knowledge rule (a repo's facts in its `docs/`) is superseded by 0027.

## Context
ADR 0002 retired the Basic Memory vault because it was written much and read little: over four months, 24 searches and 6 graph walks against a steady stream of writes. Knowledge moved to each repo's `docs/` and to the private `handbook` repo.

That measurement was right about the numbers and wrong about the cause. Two vaults failed the same way, the Basic Memory vault of 2025 and the Obsidian setup before it. Agents wrote notes and nobody read them, because nothing put a note in front of a session. A session had to think of searching, and it rarely did. The notes were also never updated: each write added a file, so the vault described many past states instead of the current one.

The handbook had the same gap. By November 2026 knowledge sat in four places: each repo's `docs/`, the handbook, 47 auto-memory files in seven `~/.claude/projects/*/memory/` folders, and the global rules. A session got the rules and a pointer to `docs/overview.md`. What was decided last week in another repo, which CLI hangs without a token, how Max wants a reply worded: the model found out again or never. Setting up a machine took three repos: kitsune, dotfiles and the handbook.

The two missing mechanisms are push and update. Push: the knowledge arrives in the session without the model asking. Update: a write replaces the fact it changes instead of adding a second note.

The spec is in [specs/second-brain/](../specs/second-brain/spec.md).

## Decision
The brain is one Basic Memory project, `brain`, in the `brain/` folder of the kitsune checkout. Every note describes the current state of one thing in one of eight spaces (`me`, `projects`, `decisions`, `infrastructure`, `people`, `learnings`, `sessions`, `tasks`). The shape (README, templates, one `.gitkeep` per space) is committed. The content is ignored by git and stays on the machine.

The plugin's hooks push it:

- every session starts with a brief from the brain,
- every prompt of five words or more brings the notes that match it,
- a failed command brings the matching gotchas,
- the plugin's agents get the project note and the matching learnings.

The hooks write it back. At the end of a turn, and before a compaction, a retain on Sonnet extracts the facts worth keeping, checks each against the notes that match it, and changes the note in place: a changed fact replaces the old line, a repeated fact is skipped, an ended fact is removed. Only session notes append. The retain is Hindsight's retain and consolidation flow, ported as two prompts and a shell loop.

All writes go through Basic Memory's own tools. A guard denies a hand-written file in the brain, a folder-wide delete, and any agent write under `decisions/`.

One rule for knowledge: a fact that describes one repo goes in that repo's `docs/`, anything else goes in the brain. The handbook and the auto-memory files are imported into the brain by `brain-import.sh`. The machine setup of the dotfiles repo moves to `bootstrap/`.

## Consequences
- A session knows what other sessions learned, without asking.
- Cloud sessions and Cowork cannot read the brain, which is a local folder. Their cross-repo context is what Max pastes in. 0002 named this cost as the reason to keep knowledge in git, and it is now accepted.
- The handbook and dotfiles repos retire. Max deletes them after he has checked the import.
- Kitsune plus a copy of the `brain/` folder is a complete machine: `bootstrap/install.sh` installs the packages, the config, the plugin, Basic Memory and the brain project. This replaces the no-installer point of 0006. Files are still copied, never symlinked.
- The hooks fire in every session on the machine, in every repo. Until the brain project is registered they do nothing, and they fail open when Basic Memory or the model is unreachable.
- The retain costs one or two Sonnet calls about every ten minutes of work, in the background, on the subscription. The import costs one Sonnet call per document.
- A wrong triage can replace a true fact. Every operation is logged with its fact and verdict, the session note keeps the raw record, and `/kitsune:brain consolidate` repairs a space.
- The brain's content is not backed up by git. Copying the folder is the backup.
- Door: two-way. Cost if wrong: the notes are plain Markdown, so moving them to a repo or another store is a copy.

## Alternatives considered
- The handbook repo as the brain. It is in git and readable from cloud sessions, but a private repo still needs push and update, and every retain would be a commit.
- A separate private repo for the brain. Same as the handbook, plus one more repo to clone and keep in step with the harness that reads it.
- Hindsight with Postgres. The best retain and consolidation flow found, but it needs a resident server and a database, which this machine does not run. Its prompts are ported instead.
- Mem0 in the cloud. Knowledge leaves the machine, and it needs an API key outside the subscription.
- Keep 0002. The knowledge stays where it is and keeps reaching no session.
