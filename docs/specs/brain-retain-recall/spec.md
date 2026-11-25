# Spec: The retain knows who said it, and the recall has a floor

Status: approved
Intent: ./intent.md

## Requirements

Words used below. A fact is one entry of the extract's answer. Its basis says where it comes from: `max` when Max said it or confirmed it, `observed` when the work itself showed it (a command, a file, an error and its fix, as the assistant reports it), `proposed` when the assistant suggested, recommended, planned or concluded it and Max has not confirmed it. A fact that is held back is one the retain treats as proposed. The open list is the list of held-back facts of one session, kept in that session's retain state. The triage is the step that compares facts with the notes and edits them. The queue is the list of facts that wait for the next triage.

### Which facts reach the notes

- P1 The extract's answer gives every fact a basis, and the prompt sent to the model names the three values and what each means.
- P2 A fact with the basis `max` goes to the triage.
- P3 A fact with the basis `observed` goes to the triage.
- P4 A fact with the basis `proposed` is held back: it reaches no triage, no queue and no note outside `sessions/`.
- P5 A fact with no basis, or with any other value, is held back.
- P6 A fact of the category `next` with the basis `observed` is held back. A plan cannot be observed.
- P7 A fact of the category `next` with the basis `max` goes to the triage.
- P23 A fact that is already in the queue when a run reads it goes to the triage without a look at its basis. It was checked when it was extracted, or it was queued before this change.

### What the session note shows

- P8 Each proposal in the open list that has no line yet gets one line `- [proposed] <fact> (source)` in the run's block of the day's session note, whatever its space.
- P9 An entry of the summary's `decided` list with the basis `max` is written as `[decided]`.
- P10 An entry of the `decided` list with any other basis, with none, or given as plain text, is written as `[proposed]`, unless P34 applies.
- P34 A `decided` entry that is not `max` and whose text, after the whitespace collapse of P33, equals that of a proposal in the open list as this run leaves it, or of a held-back fact in the same answer, gives no line of its own, so one suggestion gives one line.
- P11 The `worked_on` and `open` entries are written as before.
- P12 A run whose summary is empty and whose facts are all held back still writes its block.
- P27 The template of the session notes allows the category `proposed`.
- P33 Every line the retain writes into the session note is one line, whatever the text from the model holds: each run of whitespace in a held-back fact or in a `decided`, `worked_on` or `open` entry becomes one space. An entry that is not text, or has no text left, gives no line.

### How a proposal gets confirmed

- P13 Each held-back fact enters the session's open list with an id that is unique in that session.
- P31 A held-back fact whose text equals that of a proposal in the open list, as the list was when the run read it, is not added again and gets no second line in the session note. A proposal that left the list in an earlier run does not count.
- P14 The open list holds at most 20 proposals. The oldest over the cap are dropped and logged, those whose line is in the session note first. A dropped proposal whose line was not written still gets its line in this run's block.
- P15 The next extract of the same session is given the open proposals with their ids.
- P16 When the extract's answer names a proposal's id as confirmed, the stored fact goes to the triage of that run and leaves the open list.
- P17 When the answer names an id as rejected, the proposal leaves the open list and nothing is written.
- P18 An id in either list that is not in the open list is ignored and logged. So is a `confirmed` or `rejected` entry that is not a list.
- P19 An id named as confirmed and as rejected in one answer counts as rejected.
- P20 A proposal the answer does not name stays in the open list.
- P29 The limit of ten facts per extract applies to the facts for the triage, and on its own to the held-back facts. Confirmed proposals count against neither. The queue's cap of 30 still holds.
- P32 A note under `sessions/` is never among the notes a fact is compared with in the triage. A confirmed proposal is therefore not judged as a repeat of its own `[proposed]` line.
- P30 A confirmed proposal for a space the retain may not write is dropped and logged, as a new fact for that space is.

### Before compaction, and when something fails

- P21 In the run before compaction a held-back fact goes to the session note and the open list, as in a full run.
- P22 In the run before compaction a confirmed proposal joins the queue with the new facts.
- P24 A state file that has no open list is read as one with an empty list.
- P25 When the session note cannot be written, the held-back facts still enter the open list, the error is logged, and their lines go into the next block that is written.
- P28 When the extract gives no answer or an answer of the wrong shape, the open list is unchanged.
- P26 The run's line in the retain log lists the held-back facts and the confirmed and rejected ids.

### The floor of the recall on a prompt

The prompt's words are the words the full-text query uses today: three letters or more, no stop words, at most 24. The weight of a word is `ln((N + 1) / (n + 1))`, with N the notes in the brain's index and n the notes that hold the word. A note's share is the weight of the prompt's words it holds divided by the weight of all the prompt's words.

- F1 The recall on a prompt keeps a note whose share is 0.5 or more.
- F2 It keeps a note that has two or more different words of the prompt in its title or file name, whatever its share. The file name is the part of the path after the last slash, without its extension, so the folder name does not count. A word that is in the title and in the file name counts once.
- F3 It drops a note that meets neither.
- F4 A word of the prompt that no note holds counts in the total with its full weight.
- F5 When every word of the prompt has the weight zero, no note is dropped.
- F6 The floor is applied before the list is cut, so a kept note further down the index's order takes the place of a dropped one.
- F7 When the index found notes and the floor dropped all of them, the prompt gets no recall block and Basic Memory's own search is not run.
- F8 When the index finds nothing or cannot be read, Basic Memory's own search runs as before, and the floor does not apply to its results.
- F9 The recall on a failed command has no floor.
- F10 The recall in a subagent's brief has no floor.
- F11 The retain's search for the notes that match a fact has no floor.
- F12 The floor needs no model call and no call of Basic Memory.
- F13 When the share cannot be computed, the notes are returned as they would be without the floor. Basic Memory's own search does not run for that reason.

## Design

### The retain

The extract's answer gains a basis per fact, a basis per `decided` entry, and two lists of ids:

```json
{"facts":[{"what":"...","space":"...","category":"...","search":"...","kind":"state","basis":"max"}],
 "confirmed":["P1"],"rejected":["P2"],
 "session":{"worked_on":["..."],"decided":[{"what":"...","basis":"max"}],"open":["..."]}}
```

The model gives the label, the script decides what the label allows. The script reads the basis once, when it reads the extract's answer, and splits the facts in two: those for the triage and those held back. Everything after the split works as today for the first group. The second group never enters the code path that can write a note outside `sessions/`.

The extract's input gains one section, the open proposals with their ids. The prompt tells the model to name an id as confirmed only when Max agreed to it in this part of the transcript, to name it as rejected when he turned it down or replaced it, and to give a replacement as a new fact with the basis `max`.

The session's state file gains the open list and a counter for the ids:

```json
{"offset":120,"at":1764000000,"pending":[],"proposals":[{"id":"P1","what":"...","space":"projects","category":"next","search":"...","kind":"state","noted":true}],"next_proposal":2}
```

`noted` says that the proposal's line is in the session note. The open list lives and dies with the session's state file. The line in the session note stays.

The prompt also tells the model to name a confirmed proposal by its id only, not as a new fact as well, so it reaches its note once.

### The floor

The fast path already reads the index once per prompt. With the floor it asks, in the same statement, which of the prompt's words each note holds and how many notes hold each word. The share and the count of title and path words are computed from that answer. The recall on a prompt asks for the floor. The other callers of the same helper do not, so their behaviour does not change.

The title and file name words of a note are the lower-case runs of letters, digits and underscores in its title and in its file name, which is its path without the folder and without the extension.

### Measured

On the real index, 570 notes, read only, with 12 prompts and 7 error texts, looking at the first 12 notes in the index's order:

| Input | Result with the floor |
|---|---|
| A prompt about something the brain does not know (espresso machines) | 0 of 12 kept. The highest share was 0.43 |
| Five prompts that name one thing the brain knows | The note named after that thing was kept each time, with shares from 0.66 to 1.00 |
| The two prompts that started this work | 2 of 12 kept each, the project note and the day's session note |
| A prompt with two made-up words out of six | The project note was dropped at a share of 0.38. Two notes stayed through their titles |
| An error text from zsh about a glob | The note about zsh gotchas was dropped at 0.37. A note with `exit` and `code` in its title was kept, as for 5 of the 7 error texts |

The last row is why F9 says the recall on a failed command has no floor.

## Constraint mapping

| Constraint (from intent) | How the design satisfies it |
|---|---|
| The brain loses no fact | A held-back fact is in the session note (P8) and in the open list (P13), and reaches its note when Max confirms it (P16). The queue is untouched (P23) |
| A prompt does not get slower | One index read, no model call, no Basic Memory call (F12). Acceptance names the measurement |
| No chore for Max | No review queue. A confirmation in the conversation is the only step (P16) |
| No brain hook can block a session | No new exit path. P25 and P28 name what happens on a failure |
| Notes only through Basic Memory | The session note line goes through the same calls as today (P8) |

## Out of scope

- A review queue with trust levels, as OpenJarvis has it.
- A floor for the recall on a failed command and for the subagent's brief.
- Changes to the triage prompt and to Basic Memory's own search.
- Carrying a proposal from one session to the next.
- Removing lines the retain wrote from proposals before this change.

## Areas of concern

- The basis is the model's label. The script enforces what a label allows, not whether the label is right. A model that labels a suggestion `max` gets it through. P5 and P6 are the backstop for a missing label and for a plan.
- The extract does not see tool results, only the assistant's text and the names of the tools. `observed` therefore means what the assistant reports about the work. A wrong report enters as observed.
- A fact held back by mistake stays out of its note until Max confirms it or says it again. It is not lost, but nothing reminds him.
- A proposal Max confirms in a later session is not carried. The model sees his words there and can extract the fact anew with the basis `max`.
- Session notes can be recalled. A `[proposed]` line shows its state through its category.
- The share favours long notes, which hold more of any prompt's words.
- A prompt made mostly of words the brain has never seen recalls little, also for the one thing in it that the brain knows. The project note of the repo still comes with the session brief.
- The brain's notes about the retain and the recall describe the old behaviour until the retro after the merge updates them.

## Open questions

None.

## Acceptance

The seam is the brain's test file: the hook scripts fed the input Claude Code sends, against a throwaway brain with its own Basic Memory config and a stand-in for the model that returns canned answers. Every requirement P1 to P34 and F1 to F13 has a test with its id in the test's name, with a pair for each rule that keeps and drops: a fact that reaches a note and one that does not for P2 to P7, a line written as `[decided]` and one as `[proposed]` for P9 and P10, a note kept and a note dropped for F1 to F3.

`bash claude/plugins/kitsune/tests/brain.test.sh` and `bash test.sh` are green, and `shellcheck -S warning` is clean for the changed scripts.

Two checks are the verifier's, outside the test runner:

- One live extract on Sonnet, through the plugin's own helper for a nested model call, in a throwaway brain: a short transcript in which the assistant recommends a next step and Max has not answered gives that fact the basis `proposed`, and a second one in which Max says yes names it as confirmed.
- The fast path timed on the real index, read only, with and without the floor, for three prompts. The floor may add at most 150 ms.

Not proven by the build: how well the model labels real sessions. The first days after the merge show it: `[proposed]` lines in the session notes, and the held-back facts in the retain log.
