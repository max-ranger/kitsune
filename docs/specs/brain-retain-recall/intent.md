# Intent: The retain knows who said it, and the recall has a floor

Status: ready
Author: Maximilian Ranger

## Problem

Two gaps in the brain hooks, both found when the memory of OpenJarvis was compared with the brain.

The retain cannot tell what Max said from what the assistant proposed. Its prompt asks the model to leave out anything Max did not confirm, and nothing checks the answer. In the session that compared the two systems, the retain wrote three `[next]` lines and one `[decided]` line into the project note from suggestions of the assistant, before Max had answered. A note then states a plan or a decision that nobody made.

The recall on a prompt has no floor. The fast path joins the prompt's words with OR and takes the first notes in the index's order, so a prompt about something the brain knows nothing about still brings six notes. Each of them costs context and reads like knowledge.

## Proposed outcome

A fact reaches a note outside `sessions/` only when Max said or confirmed it, or when the work itself showed it. What the assistant proposed is written to the day's session note as `[proposed]` and waits. When Max confirms it later in the same session, it goes to the notes then.

A prompt brings a note only when the note covers at least half of what the prompt's words weigh, or carries two of them in its title or path. A prompt that matches nothing well brings nothing.

## Affected users & systems

- Every session on the machine: the retain at the end of a turn and before compaction, and the recall on every prompt of five words or more.
- The plugin: the retain script, its extract prompt, the shared brain helpers, the prompt hook, the brain tests and their fixtures.
- The brain's shape: the template of the session notes gains one category.

## Constraints

- The brain loses no fact. What is held back stays readable in the session note and can still reach its note.
- A prompt does not get slower in a way a person notices. No new model call, no new process per prompt beyond the one index read.
- No chore for Max: no queue to review and nothing to approve by hand.
- No brain hook can block a session. Every path still exits 0 and prints nothing or one injection.
- Notes are written only through Basic Memory, never by hand.

## Open questions

None.
