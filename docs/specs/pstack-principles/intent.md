# Intent: pstack's principles in every session

Status: ready
Author: Maximilian Ranger

## Problem

Kitsune tells its agents what to do at each stage. It says little about how to decide well inside a step: when to stop patching and test the premise, when to build a tool instead of editing by hand, what a test has to prove.

pstack, the plugin in `cursor/plugins`, holds 24 short principles for exactly that, 337 lines in all. Its author keeps an index of them in every session. The index says when each one applies, and the agent reads a principle's file only when its trigger fits.

None of that text is in Kitsune today. The comparison of 2026-12-21 listed it, and Max chose on 2026-12-22 to take it first, with exact wording.

No run of Kitsune shows a weak spot that a principle would have closed. This change rests on Max's judgment of the source, not on a measurement.

## Proposed outcome

The 24 principle files are in the plugin, byte for byte as upstream wrote them. A test fails when one of them differs from upstream's copy at the pinned commit.

The index loads in every session, so chats, fixes, chores and pipeline agents all see when a principle applies. An agent that applies one reads its file first and names it in its report.

Where a principle and one of Max's rules or a gate differ, the rule and the gate win. No principle file is edited to settle that.

## Affected users & systems

- Max, in every session on the machine: about 50 more lines of always-on rule text, and answers that name a principle when one shaped a decision.
- The builder and the reviewer of the pipeline, in every repo.
- The plugin's references, its credits and its tests.
- The live copy of the rules in `~/.claude`, which Max installs after the merge.

## Constraints

Max named these as failures for the whole upgrade:

- Less autonomous work.
- Worse code quality.
- The new setup does not get called.

Standing rules that stay: vendored text is pinned and never fetched on its own, exact wording is copied and never retyped, a short skill menu, no model of another vendor, Max merges.

## Open questions

- [ ] How often an agent reads a principle's file and names it in a report. Owner: the session that sorts the next three pipeline runs. Needed by: the third run.
