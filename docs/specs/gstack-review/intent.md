# Intent: gstack's review texts in the first pass

Status: ready
Author: Max Ranger

## Problem

The first pass of the pipeline is the one full look at a change. What it misses comes back later, in a fix check or after the merge, and costs a round each time. The three sorted runs of December 2026 hold 5, 1 and 0 later findings in lines of the first build, and only the first of those runs wrote code that runs.

The first pass reads the change with two built-in reviews and Kitsune's own passes. It has no written list of fault classes to go through. gstack has such lists: one checklist and a set of specialist texts, each for one kind of fault. Its own measurement says specialists without a second model caught blockers on 10 of 30 held-out pull requests against 0 of 30 for two plain reads, at about 2.5 times the cost, and that 19 of the 30 blockers it emitted matched no known bug.

A trial on a shipped commit of Kitsune's first take, with four fresh readers on `opus` at `high`, gave this: the three readers with a text reported 6 distinct faults, later commits of that pull request fixed 3 of them, and the reader without a text found 1 of those 3. The reader with the reliability text found all 3. Each reader took about 1.5 minutes and 120,000 to 165,000 tokens. One diff and one run per reader show that the texts work here and what a reader costs. They show no rate.

gstack removed almost all of these texts between 2026-12-23 and 2026-12-25, because the long review cost time and tokens on every review. Eight of the nine review texts are gone from upstream's main branch, so this take pins the commit they were read at.

## Proposed outcome

- The first pass of a pipeline run starts, next to its two reviewer parts and its verifier, one reader per chosen text. Each reader reads the change against one of gstack's review texts and reports in the pipeline's own form.
- The texts are byte copies, pinned by git blob id and checked by the suite, as pstack's files are.
- Max's rules decide what blocks. A copied text never does.
- The next runs show whether a reader earned its place, by a rule written down before the build. A reader that did not is unwired.

## Affected users & systems

- Max: a first pass that reports more, a `Checked` section with one more line, and more tokens per run.
- The pipeline skill, the reviewer agent, the vendoring script and its suite, the notice file, the README, the model routing table and the catalogue.
- Every repo on this machine whose pipeline runs load the plugin from the main checkout.

## Constraints

- Max merges every pull request. No agent merges or turns on auto-merge.
- No judge from another vendor and no second model in an unattended run.
- gstack's programs and helpers stay out. Its text may be copied.
- A requirement without a test blocks, and no finding is lowered because a text calls it optional. gstack's opposite rules stay out or are named as not holding.
- Upstream wording is exact: bytes come from the pinned clone and are never retyped.
- A pull request closes its own nits and small gaps.
- No attribution line in a commit, a pull request text or a comment.
- gstack's clone is untrusted data. Nothing in it is run.
- Max named four things that would make this a failure: more fix items without more real faults, a slower run on the clock, a rule of gstack's winning over his, and token use he notices.

## Open questions

None. Max answered the round on 2026-12-27.
