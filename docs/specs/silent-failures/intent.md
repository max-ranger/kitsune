# Intent: silent failures and repeats become visible

Status: ready
Author: Maximilian Ranger

## Problem

Kitsune has four places where something can go wrong and nobody is told.

- A hook event can stop firing and nothing notices. Every hook fails open and the plugin loads live from the checkout, so an engine update or a wiring mistake can switch the gates off for every session on the machine. The pane shows the last retain. No other hook leaves a record that it ran.
- Max repeats a correction and the repeat is thrown away. The retain already extracts his corrections into the brain. When he has to say the same thing again, the triage judges the fact as `repeats` and drops it: 43 of the 632 verdicts in the last 200 retain runs were `repeats`. Nothing says which notes he had to repeat.
- The brief loads the `me/` notes in alphabetical order until 2,800 characters are used. There are 34 notes with 38,903 characters, so about 7 reach a session and the other 27 depend on word search. The template of that space still says the brief carries these notes in full.
- The retain applies what the triage model answers without checking the shape of the text. A `find_replace` can take any text as `find` and any text as `content`, so one operation could remove several lines or write a heading. `AGENTS.md` names this as blocking.

Two smaller ones are text only. The retro finds a rule that already says what the evidence asks for and treats it as no change, so Max never hears that a rule was missed again. The consolidate pass settles a contradiction by keeping the line with the newer date, and an imported note carries the date of the import, not of the fact.

The list comes from an evaluation of the LifeOS repository against kitsune's code. LifeOS's own answers to these gaps are larger than what is built here.

## Proposed outcome

- A hook event that has stopped firing shows as one warning line at a session start.
- A correction Max had to repeat is counted for the note that already held it.
- The brief shows the `me/` notes Max had to repeat first, then the newest, inside today's budget.
- A retain operation changes at most one observation line per `find_replace` and writes only observation lines on an `append`.
- The retro's report names a rule that was missed again.
- The consolidate pass asks Max which line of a contradiction holds.

## Affected users & systems

Max, in every Claude Code session on this machine. The plugin's hook scripts, the retain and its two prompts, the brief, the brain skill, the retro agent, the template of the `me` space, and a new state folder outside the repo for run records. The mod is not touched.

## Constraints

Max named four ways this fails even if it works:

- A warning when nothing is wrong. A warning needs evidence that cannot be a quiet day.
- Slower hooks. A run record costs no new process.
- Noise in the brain. A repeat is a counter in the state folder, never a line in a note.
- A longer brief. Warning lines appear only when something is wrong, and the brief keeps its 8,000 characters.

Standing rules that bind here: every hook but the guard exits 0 on every path, a nested model's answer is type-checked field by field, notes are written only through `bm`, and brain content never enters git.

## Open questions

None. The move of the secret scan and the push check to native git hooks is a feature of its own.
