# Intent: pstack's playbooks in Kitsune's own skills and agents

Status: ready
Author: Max Ranger

## Problem

Kitsune's agents and skills say what to build and which gates it passes. For some kinds of work they say little about how the work is done well: a refactor that must not change behaviour, a fault that needs evidence before a fix, a number that must be measured before and after, a screen that must look the same after a migration, a diagnosis from a running process or from a capture, a pause another session can resume.

pstack (the plugin in `cursor/plugins`, MIT) holds a short playbook for each of these. Max read the comparison of 2026-12-21 and decided on 2026-12-22 to take from pstack everything that looks useful, with its exact wording, adjusted to Claude Code's tools and skills, in three pull requests. The first took the principles. This is the second: the playbooks, added to Kitsune's own skills and agent files where one looks promising. The third takes the skills and the PR template.

The playbooks were written for Cursor and for pstack's own skills. They name tools Claude Code does not have, skills Kitsune does not have yet, and steps Kitsune's rules forbid (a commit before review, a merge, a question in an unattended run). Copied as they are and without a reading aid they would mislead an agent. Retyped and adjusted they would no longer be upstream's wording, and nobody could check them against the source.

## Proposed outcome

- Fifteen of pstack's twenty-two playbooks are in the plugin as byte copies, pinned to their git blob ids like the principle files.
- A short rule that loads in every session says which playbook fits which work.
- One reference file says what each Cursor tool, pstack skill and forbidden step in the playbooks means in a pipeline run and in a session, and that Kitsune's rules, gates and agent files outrank a playbook.
- The builder, the verifier, the reviewer, the bug skill, the feature skill and the plan template point at the playbooks that fit their work.
- A report names the playbooks that were read, so Max sees whether the take is used.
- The NOTICE file names what was taken and what was not, and three older faults in it are fixed.

## Affected users & systems

- Max: every session loads one more short rule, once he has run the setup's config step.
- The pipeline's builder, verifier and reviewer, the `diagnosing-bugs` and `feature` skills, the plan template.
- The plugin's folder of pstack copies, its manifest and the test of the copy script.
- `NOTICE.md`, the README, `AGENTS.md`, the plugin version.

## Constraints

- Upstream's text is never retyped. It comes from a local clone at the pinned commit through the copy script, and the check proves the bytes.
- Nothing from the clone is run.
- No judge from another vendor, no poller on a pull request, no message to the outside without asking.
- Max merges every pull request himself. No playbook step makes an agent merge, commit before review, or ask in a pipeline run.
- A pull request still closes its own gaps and nits.
- The take must not make runs less autonomous, lower code quality, or add a setup nobody calls.
- The copy script, the pipeline skill, the shipper and every gate stay as they are.

## Open questions

None. Max answered the round of 2026-12-24: fifteen playbooks with a rule index, the repo's own screenshot comparison for visual parity, go.
