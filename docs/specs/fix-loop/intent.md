# Intent: one full pass, one fix, a check of the fix

Status: ready
Author: Maximilian Ranger

## Problem

The pipeline follows every fix round with a new full review of the whole change. Each full review samples the change again and returns a few more items, so a run does not settle.

Evidence, from the run records:

- One run on 2026-12-22 in another repo: 26 minutes of build, then 157 minutes in 11 reviews, 102 minutes in 9 fix rounds and 50 minutes in 3 verify runs. About 10 hours from start to PR.
- The limit of three fix rounds stopped that run five times. Each stop waited for Max, once for 3 hours 43 minutes. The run had eight rounds in the end, so the limit capped nothing.
- Of its 13 recorded blocking findings, 6 were a requirement without a test. Reviews reported them one or two at a time, across five reviews. Three of them were there for the first review to find.
- 5 of the 13 were bugs a user would have hit. The loop has value. Its price is the problem.
- Four reviews were told to look only at the last fix round. They took 11 to 27 minutes, as long as a full review, because the review skills read the whole uncommitted change whatever the brief says.
- In the nine runs before, 57 of 103 later blocking findings sat in lines a fix round wrote, and 13 of 65 fix rounds were started by nits alone.

## Proposed outcome

A run has one full look at the change, done by three agents at the same time. One fix round takes everything they found. After that only the fix is checked. A second fix round is the last one. The run then opens the PR, and names in it whatever is still open, instead of waiting for Max.

A requirement without a test is found once, in full, before the first review ends.

The report says what was checked and what was looked at only once.

## Affected users & systems

- Max, in every repo that runs the pipeline: shorter runs, no stop before a PR for an open finding.
- The pipeline skill, the builder, reviewer, verifier and shipper agents, the model routing table.
- The pane: its fix-round limit, and stage entries that now run side by side.
- Other repos need no change. Their `AGENTS.md` review sections stay as they are.

## Constraints

Max named all four as failures on 2026-12-22:

- A real bug reaches a PR that the old loop would have caught.
- A run stops and waits for Max before a PR exists.
- Nits or small gaps are left open in the PR.
- The report does not show what was checked and what was skipped.

Standing rules that stay: a PR closes its own nits and small gaps, a verifier run is the last thing before the ship, only green heads are pushed, Max merges, no model of another vendor.

## Open questions

- [ ] How many stage minutes and fix rounds the next three pipeline runs need, against 340 minutes and 8 rounds. Owner: the session that sorts those runs. Needed by: the third run.
