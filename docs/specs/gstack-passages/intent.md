# Intent: five passages of gstack's for the rules, the verifier, the builder and the retro

Status: ready
Author: Maximilian Ranger

## Problem

The comparison of 2026-12-21 named nine passages of gstack's that are no review texts and that Kitsune had no counterpart for. Max approved taking them on 2026-12-26 as the fifth take. The take list was written before pstack's principles, playbooks and skills and before gstack's review texts came into `main`, so each row was read again against today's `main`.

Five rows still name an instruction that nothing in `main` gives at the moment it is needed:

- No rule tells an agent to name the kind of evidence behind a claim, to probe a claimed limit before it blocks on it, or to count agreeing agents as one datum. The verifier and the builder each have one sentence on real output, and a reader has three pinned lines on a claim that something is safe.
- No rule or agent text says that a gate is never weakened to pass it. The hooks catch three of the five cases after the fact: a suppression, `--no-verify` and a lint config. The review checklist's section on gates is read only by a reader, after the build.
- The verifier has no list of what to prove for a change without a UI. Its steps name a CLI call and a curl, and nothing on input rules, exit codes, retries, duplicates or recovery.
- The four questions that decide whether a test is worth writing stand in one of gstack's review texts, which only the `testing` reader reads, after the build and only for a change of 50 code lines or more. The builder never reads them before it writes a test.
- Nothing tells the retro agent, or anybody who changes a skill, to change the line that already covers an idea before adding a new one, or on which level a fact belongs. The retro adds up to three rule changes a run.

Four rows are covered by now or cannot hold here, and they are left. Max decided on 2026-12-28 to leave three: the reuse ladder, the notes for one model family, and the text on when to cut a skill or a gate. The form of a plan review finding is left by a ruling: he saw that verdict in the round and was offered no option for it.

## Proposed outcome

- The two passages for every agent, on evidence and on gates, load in every session and in every plugin agent, with upstream's exact wording.
- The verifier reads gstack's contract map when a change has a surface without a UI, and reports an outcome for each row.
- The builder reads gstack's test value bar before it writes a test.
- The retro agent, the builder on a step that changes guidance text, and a session that follows the playbook for writing a skill read gstack's levels table and its edit ladder.
- Every copied line is pinned by hash at the commit the take list was read at, and the check that take four built fails when one byte of it changes.
- The pull request says for each of the nine rows whether it was taken, where it loads and what loads it, or why it was left.

## Affected users & systems

- Every Claude Code session of Max's, in every repo, once he has run the installer step: one more always-on rule file.
- The pipeline's builder, verifier and retro agents, through their agent files.
- The kitsune repo: the vendoring script and its two suites, `references/`, `claude/rules/`, the notice, the README and `AGENTS.md`.

## Constraints

- Max named two things that would make this take a failure even if it works: a slower run on the clock, and token use he notices.
- Upstream wording is exact. Bytes come from a clone at the pinned commit, never retyped.
- gstack is out for its programs and helpers. Text that lets a bounded bug ship stays out.
- No judge or model from another vendor, no poller, no message to the outside.
- The pin stays `aedf1bd580711cb44749fab1b477ae25319d0e73`. A move to a later upstream commit is Max's.
- A change under `claude/rules/` is live only after Max runs `bash bootstrap/install.sh --only claude-config` from the main checkout. This run never runs the installer without `--dry-run` and changes nothing under `~/.claude`.
- `docs/specs/gstack-review/` belongs to another session, and this take changes nothing under it. Another session's pull request has removed the folder from `main`.
- Max merges the pull request himself.

## Open questions

None.
