# Intent: pstack's skills at the place of work

Status: ready
Author: Max Ranger

## Problem

Kitsune's agents know what to build and which gates the work passes. Three things they still do badly or not at all:

- A change is verified by its tests and by a second look in words. Nobody finds the one fact the change is safe because of and proves it with a run.
- A product repo has no written way to start its app and drive a feature as a user does. Each verify run works it out again from the agent guide and generic tools.
- A rule that was missed twice gets written a third time. The retro can only change rule text, and text that nobody enforces was already skipped.

pstack (the plugin in `cursor/plugins`, MIT) holds a short skill for each of these and for a few more kinds of work: sketching a shape before code, planning work that fits no playbook, asking why code is the way it is, a failing test first, catching Max up after a run. Max read the comparison of 2026-12-21 and decided on 2026-12-22 to take from pstack everything that looks useful, with its exact wording, in three pull requests. The first took the principles and the second the playbooks. This is the third.

The skills were written for Cursor and for each other. They name tools Claude Code does not have, skills Kitsune did not take, and steps Kitsune's rules forbid: a second vendor's model, a commit before review, a question in an unattended run. Copied without a reading aid they would mislead an agent. Retyped they would no longer be upstream's wording.

The second take also showed where the cost sits. Almost every review finding was in a sentence of Kitsune's own, and none in a copy. So this take keeps its own sentences few and gives each one a check from the start.

## Proposed outcome

- Thirteen of pstack's skills and upstream's page that maps Cursor's names to Claude Code are in the plugin as byte copies, pinned to their git blob ids.
- A short rule that loads in every session says which skill fits which work.
- The names reference says what the names in the skills mean here, and which parts of upstream's page do not hold.
- The verifier proves the one fact a change is safe because of, in every full verify.
- A repo with an app gets a verification skill of its own, written by the builder as the first step of the first feature that needs the running app. The verifier reads it when it boots the app.
- The retro may open one check per run for a rule that was missed again.
- The pipeline's report opens with what waits on Max.
- The feature skill sketches two shapes before it asks, and has a method for work that fits no playbook.

## Affected users & systems

- Max: every session loads one more short rule once he has run the setup's config step. A pipeline report starts with what he has to decide. A retro can bring one more pull request, a check.
- The pipeline's builder, verifier, reviewer and retro agent, the `feature`, `pipeline` and `retro` skills, the plan template.
- The TypeScript rule, the docs rule and the global instructions file.
- The plugin's folder of pstack copies, its pin file and the test of the copy script.
- `NOTICE.md`, the README, `AGENTS.md`, the catalogue, the plugin version.

## Constraints

- Upstream's text is never retyped. It comes from a local clone at the pinned commit through the copy script, and the check proves the bytes.
- Nothing from the clone is run.
- No judge or model from another vendor, no poller on a pull request, no message to the outside without asking.
- Max merges every pull request himself. No skill step makes an agent merge, commit before review, or ask in a pipeline run.
- A pull request still closes its own gaps and nits.
- The take must not make runs less autonomous, lower code quality, or add a setup nobody calls.
- The copy script and every gate stay as they are.

## Open questions

None. Max answered the round of 2026-12-26: the skills now and the pull request text in a follow-up run, the builder writes a repo's verification skill, the retro may open one check per run, the core set of skills plus `ketchup`, `bro`, `interrogate` and `in-your-own-words`, pointers and one index rule, go.
