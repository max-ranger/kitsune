# Rulings: Kitsune, the agent OS

Decisions made without Max during this build. Each one: decision, why, cost if wrong. A wrong ruling is fixed in the rule that should have caught it, not in the run.

| Date | Decision | Why | Cost if wrong |
|---|---|---|---|
| 2026-10-29 | The reference feature for R11 is Argos `sign-names`. | The smallest approved Argos spec with nothing built, so one run goes from plan to PR. | Pick another and rerun, half a day. |
| 2026-10-29 | The plugin keeps the name `ranger-claude` and the marketplace `ranger`. | A rename touches hook markers, agent names and every repo's settings. It can ride along with the mod in step 3. | A second settings change in every repo. |
| 2026-10-29 | ADRs moved from dotfiles keep their numbers, so kitsune's sequence has gaps. | Renumbering breaks the links inside them. | None, the gaps are documented in ADR 0024. |
| 2026-10-29 | The baseline for R11 comes from an existing transcript, not from building a feature the old way first. | A deliberate old-way run costs a feature's worth of work for one number. | A noisier baseline. Named in this file when taken. |
