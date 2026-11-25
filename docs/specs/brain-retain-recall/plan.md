# Implementation Plan: The retain knows who said it, and the recall has a floor

Status: approved
Spec: ./spec.md

## Overview

Two changes to the brain hooks, with no shared code. The retain splits the extract's facts by their basis before anything else happens to them, writes the held-back ones to the session note, and keeps them in the session's state until Max confirms or rejects them. The fast index read can apply a floor, and only the recall on a prompt asks for it. The tests are new sections in the existing brain test file.

## Architecture Decisions

### The retain (`claude/plugins/kitsune/scripts/brain-retain.sh`, `prompts/retain-extract.md`)

- The split happens once, where the extract's answer is read (today the `ALL=` and `NEWFACTS=` lines). Order: split by basis first, then cut each group to its first ten (P29), then apply the writable-space filter to the group for the triage only. The basis is removed from a fact after the split, so the triage's input has the shape it has today. A fact is for the triage when its basis is `max`, or when its basis is `observed` and its category is not `next`. Every other fact is held back (P4 to P6).
- The held-back group never joins `NEWFACTS`, `PENDING` or `FACTS`. Those three are the only way to the triage and to a note outside `sessions/`.
- The state file `retain-<session>.json` gains `proposals` (a list of `{id, what, space, category, search, kind, noted}`) and `next_proposal` (a number, first id `P1`). `save_state` writes both on every call, from the script's variables. Read them where `PENDING` is read, with the same guard for a wrong type, and the next id is the `next_proposal` rounded down or one more than the highest id in the list, whichever is larger, so a `next_proposal` that is missing, not a number, not whole or too low gives no id in use (P24). `save_state` writes to a temp file and moves it into place, as `write_pane_state` does: today a failed jq leaves an empty state file, and the next run then starts at offset 0 with no queue.
- The order within a run: read `confirmed` and `rejected` and take those proposals out of the list first, then add the new held-back facts. A held-back fact whose `what` equals, as exact text, the `what` of a proposal in the list as it was read at the start of the run, or of one added earlier in the same run, is skipped (P31). The check does not look at the list after the confirmed and rejected left it, so a text that is confirmed and held back in one answer gets no second id. The others get the next ids and join the list. Over 20, the oldest proposals whose `noted` is true are dropped first, then the oldest of the others, into `DROPPED` with a reason (P14). A dropped proposal with `noted` false still gets its `[proposed]` line in this run's block (P14). A held-back fact's `what` has each run of whitespace collapsed to one space where it is stored (P33).
- `confirmed` and `rejected` are read from the extract's answer as lists of strings. An entry that is not a list is read as empty and logged. Only an id of the form `P` plus digits that is in the open list counts. Any other entry goes to `DROPPED` with a reason (P18). The line that fills `DROPPED` from the facts for a space the retain may not write assigns the variable today. It must append, or these entries are lost. An id in both lists is rejected (P19). A confirmed proposal's stored fact goes through the writable-space filter and is added to `NEWFACTS` after the new facts, outside the cut to ten (P29, P30). Confirmed and rejected proposals leave the list.
- The extract's input gains a section `Open proposals:` after the spaces, one line per proposal, `P3: <what>`. It is left out when the list is empty.
- The session block: a `decided` entry is an object `{what, basis}` or plain text. Only an object with the basis `max` gives `[decided]`. Everything else gives `[proposed]` (P9, P10), except an entry that is not `max` whose text, after the whitespace collapse, equals the text of a proposal in the open list or of one dropped over the cap in this run: it gives no line (P34). Every proposal in the open list with `noted` false gives a `[proposed]` line too (P8), and `noted` becomes true once the block was written (P25). The jq that builds the block treats a `decided`, `worked_on` or `open` that is not a list as empty, so one wrong field does not lose the block. An entry becomes a line only when it is text that is not empty after each run of whitespace became one space, or, for `decided`, an object with such a `what` (P33). Line order in the block: worked-on, decided, proposed, open.
- The open list is updated before the session note is written, and every later `save_state` call writes it, so a failed note write does not lose it (P25). A missing answer exits early and saves the list as it was read. A malformed answer does not exit: the run goes on to triage the queue, and the list it saves is the one it read (P28).
- The pane's `state.json` counts a dropped entry as an error, except the normal outcomes: an id that is not in the open list, a `confirmed` or `rejected` that is not a list, and the cap of 20. Those stay in `retain.log` only.
- `log_run` writes three more fields: `proposed` (the held-back facts of this run), `confirmed` and `rejected` (the ids that counted) (P26).
- In the run before compaction nothing differs except that the group for the triage, with the confirmed proposals, goes to the queue as today (P21, P22).
- The retain's search for matching notes leaves out `sessions/` next to `schema/` and `README.md`, in both filters: the one after the fast path and the one after Basic Memory's search (P32). Both searches fetch 8 notes, the filter runs, and then the first 3 are kept, so session notes cannot take the places of real notes.
- `prompts/retain-extract.md`: one sentence that a confirmed proposal is named by its id only and not as a new fact as well. A section on the basis with the three values and one example each, the two id lists, the new shape of `decided`, and the new answer shape. The line under "Do not keep" about what Max did not confirm changes: a guess stays out, and a recommendation, plan or conclusion of the assistant that Max has not confirmed is a fact with the basis `proposed`, when it would be worth keeping once confirmed. The first line of the file stays `# Retain: extract facts`, the test's stand-in model picks its answer by it.
- `brain/schema/sessions.md`: the `proposed` category in the frontmatter schema, in the Observations list and in the example.

### The floor (`claude/plugins/kitsune/scripts/_brain.sh`, `brain-prompt.sh`)

- `brain_search_fast <query> <n> [floor]`: with the third argument `floor`, the one SQL statement also returns, for each word of the query, the number of notes that hold it and which of the found notes hold it, and the number of notes in the brain's index. It stays one statement, a `with` clause for the found notes joined with `union all` and a column that tags each row (`hit`, `df`, `has`, `total`). The found rows carry the index's rank, and jq sorts by it, since a joined statement does not promise the order of its rows: the sqlite3 CLI prints one JSON array per statement and nothing for a statement with no rows, and the python fallback refuses a second statement. Templates (`schema/`) and `README.md` are left out of the word rows and of the total. The words are `\w` only, as today, so quoting each as `"word"` is safe in the match and in the SQL.
- The share and the title and file name count are computed in jq from that answer, on the notes grouped from the 80 rows, before the cut to `n` (F6). jq's `log` is the natural logarithm. A total weight of zero keeps every note (F5): test for it before dividing, `0/0` is an error in jq. A weight below zero counts as zero. When the jq step for the floor fails, the notes are printed as without the floor (F13), so a fault in the floor never starts the four-second search.
- With the floor, `brain_search_fast` prints `[]` when the index returned rows and the floor dropped every note, and nothing when the index returned no row or could not be read. `brain_recall <query> <n> [seconds] [floor]` runs Basic Memory's search only on empty output (F7, F8).
- `brain-prompt.sh` is the only caller that passes `floor`. `brain-failure.sh`, `brain-subagent.sh` and the retain's own call stay as they are (F9 to F11).
- Title and file name words: lower-case the title and the file name (the path without the folder and the extension), take the runs of `\w`, and count the different prompt words among them (F2). Lower-casing is ASCII only in jq.
- No plugin version bump. See the rulings.

## Task List

### Phase 1: The retain

## Task 1: Split the facts by their basis

**Description:** The extract's answer carries a basis per fact. Facts for the triage go on as today. Held-back facts become `[proposed]` lines in the session note. The `decided` entries follow the same rule. The prompt and the session template change with it.

**Acceptance criteria:**
- [ ] P1: the prompt sent to the stand-in model holds the words `max`, `observed` and `proposed` in its basis section
- [ ] P2 and P3: a fact with the basis `max` and one with `observed` are both in the triage's input and their operations are applied
- [ ] P4: a fact with the basis `proposed` is not in the triage's input, not in `pending`, and its text is in no file outside `sessions/`
- [ ] P5: the same for a fact with no basis and for one with the basis `sure`
- [ ] P6 and P7: a `next` fact with `observed` is held back, the same fact with `max` reaches the triage
- [ ] P8: each held-back fact is one `- [proposed] ` line in the session note, also when its space is `decisions`
- [ ] P9 and P10: `decided` entries `{what, basis: "max"}`, `{what, basis: "proposed"}`, `{what}` and a plain string give one `[decided]` line and three `[proposed]` lines
- [ ] P9: a `decided` entry with the basis `max` whose text equals an open proposal's is still one `[decided]` line
- [ ] P11: `worked_on` and `open` lines as before
- [ ] P12: an answer with an empty summary and one held-back fact writes a block
- [ ] P23: a fact in `pending` without a basis reaches the triage
- [ ] P27: the extract prompt's line for the sessions space, which the script builds from the template, lists `proposed`

**Verification:**
- [ ] `bash claude/plugins/kitsune/tests/brain.test.sh`
- [ ] The existing retain tests still pass. Their canned answers need a basis where they expect today's behaviour: the facts whose notes change, the `decisions` fact whose drop is logged, the facts the `PreCompact` and queue tests put into `pending`, and the `decided` entry that the session note test expects as `[decided]`
- [ ] P32: the triage's input for a confirmed proposal holds no `sessions/` path, with the day's session note carrying its `[proposed]` line

**Dependencies:** None

**Files likely touched:**
- `claude/plugins/kitsune/scripts/brain-retain.sh`
- `claude/plugins/kitsune/prompts/retain-extract.md`
- `brain/schema/sessions.md`
- `claude/plugins/kitsune/tests/brain.test.sh`

**Estimated scope:** Medium

## Task 2: The open list and the confirmation

**Description:** Held-back facts are kept per session, shown to the next extract, and go to the triage when the answer names them as confirmed.

**Acceptance criteria:**
- [ ] P13: after a run with two held-back facts the state file has two proposals with ids `P1` and `P2`, and a third in a later run gets `P3`
- [ ] P31: the same text held back again adds no proposal and no second line in the session note
- [ ] P34: a `decided` entry that is not `max` and repeats the text of a held-back fact of the same answer, or of a proposal in the open list in a later run, gives no second `[proposed]` line
- [ ] P14: with 20 open and two new, the list holds 20, the two oldest are gone and the log names them
- [ ] P15: the next run's extract prompt holds `P1: ` with the proposal's text
- [ ] P16: an answer with `confirmed: ["P1"]` puts the stored fact into the triage's input, applies its operation, and removes it from the list
- [ ] P17: `rejected: ["P2"]` removes it, and its text is in no file outside `sessions/`
- [ ] P18: `confirmed: ["P99", "x", 7]` changes nothing and the log names the ignored entries
- [ ] P19: an id in both lists is removed and not triaged
- [ ] P20: a proposal the answer does not name is still in the list
- [ ] P29: an answer with eleven facts for the triage, two held back and one confirmed proposal puts eleven facts into the triage's input (ten new and the confirmed one) and writes two `[proposed]` lines. With 30 facts in `pending` and one confirmed proposal the queue holds 30 and the log names the dropped one
- [ ] P30: a confirmed proposal with the space `decisions` is dropped with the reason a new fact for that space gets

**Verification:** as Task 1.

**Dependencies:** Task 1

**Files likely touched:** as Task 1, without the template.

**Estimated scope:** Medium

## Task 3: Before compaction, and failures

**Acceptance criteria:**
- [ ] P21: a run with the event `PreCompact` writes the `[proposed]` line and the proposal, and makes one model call
- [ ] P22: a `PreCompact` run with a confirmed proposal has it in `pending`
- [ ] P24: a state file without `proposals` runs clean and ends with a list
- [ ] P25: with a Basic Memory stand-in that fails every write to `sessions/`, the proposal is in the state file with `noted` false and the log has the error. The next run with the real one writes its line
- [ ] P28: with no answer from the model, and with `{"facts":"not a list"}`, the list is the same as before the run
- [ ] P26: the last line of `retain.log` has `proposed` with the held-back facts and `confirmed` and `rejected` with the ids

**Verification:** as Task 1.

**Dependencies:** Task 2

**Estimated scope:** Small

### Checkpoint: The retain
- [ ] Every P requirement has a test with its id in the name
- [ ] Mutation check: sending held-back facts to the triage, treating a missing basis as `max`, and writing every `decided` entry as `[decided]` each fail a test

### Phase 2: The recall

## Task 4: The floor in the fast path

**Description:** The fast index read can apply the floor. The recall on a prompt asks for it.

**Acceptance criteria:**
- [ ] F1 to F3: three seeded notes and one prompt. One note holds most of the prompt's rare words (kept by share), one holds a single common word of it and two of the prompt's words in its title (kept by title), one holds a single common word only and has that one word in its title and in its file name (dropped, and proof that F2 counts different words). Seed notes with invented words so the number of notes that hold each word is known, and write the share worked out by hand in a comment. Choose inputs whose share stays clear of 0.5 for any brain of 10 to 60 notes
- [ ] F2: a note with one prompt word in its title and another in its file name, not in its title, is kept at a share well under 0.5. Seeded after the other floor tests so their N stays
- [ ] F4: a prompt with four invented words that no note holds and one word of a seeded note gets no block
- [ ] F5: a prompt whose words are all in every note drops nothing. Proven at the helper (`brain_search_fast` with `floor`), with a brain of two notes in a second throwaway config, because no word is in every note of the shared one
- [ ] F13: with a jq stand-in that fails only for the floor's step, the notes come back as without the floor and the Basic Memory stand-in is not called
- [ ] F6: at the helper with `n` of 1, a query whose first note in the index's order fails the floor returns the next note that passes
- [ ] F7: a prompt whose notes are all dropped gives no output and no call of the Basic Memory stand-in
- [ ] F8: with the index missing, the fallback test that exists today still passes. With the index readable and no row for the prompt's words, the Basic Memory stand-in is called once
- [ ] F12: the floor test runs with the stand-ins for the model and for Basic Memory in place, and neither is called
- [ ] The existing recall tests pass unchanged
- [ ] The seeded notes for the floor are in the index before the first floor test: seed them with the other notes before the brain is registered, or write them through `bm`, and check with one index read. A test further down counts the notes in `learnings/`, so seed elsewhere or change that count

**Verification:** as Task 1.

**Dependencies:** None

**Files likely touched:**
- `claude/plugins/kitsune/scripts/_brain.sh`
- `claude/plugins/kitsune/scripts/brain-prompt.sh`
- `claude/plugins/kitsune/tests/brain.test.sh`

**Estimated scope:** Medium

## Task 5: The other callers, and the docs

**Acceptance criteria:**
- [ ] F9: the error text of a failed command that matches a seeded note by one common word still brings that note
- [ ] F10: the same for a subagent's brief
- [ ] F11: the triage's input still holds a matching note that the floor would drop
- [ ] `README.md`: the rows of the retain and of the prompt hook say what changed
- [ ] `AGENTS.md` only if a command changed

**Verification:**
- [ ] `bash test.sh`
- [ ] `shellcheck -S warning claude/plugins/kitsune/scripts/*.sh`
- [ ] `claude plugin validate claude/plugins/kitsune` and `claude plugin validate .`

**Dependencies:** Tasks 1 to 4

**Estimated scope:** Small

### Checkpoint: Complete
- [ ] `bash test.sh` green
- [ ] Every requirement P1 to P34 and F1 to F13 has a test line that names it
- [ ] Mutation check for the floor: a threshold of 0.1, a title count of one, and applying the floor after the cut each fail a test

## After the merge

- The brain's notes about the retain and the recall are brought in line by the retro, through Basic Memory.
- Nothing to install: the plugin is read from the checkout, and the session template is part of it.

## Review Focus

- **A way around the split.** Any path on which a held-back fact reaches `NEWFACTS`, `PENDING` or `FACTS`, the short form and the early exits included. That is the one thing this change must not get wrong.
- **Ids from the model.** `confirmed` and `rejected` come from a model that read a transcript anyone could have written into. Only an id that is in the open list may have an effect, and it can only move that stored fact.
- **Facts that go missing.** A fact with the basis `max` or `observed` must end up where it did before. The existing retain tests are the proof, so a changed expectation in one of them needs a reason.
- **The SQL.** The new statements use only the quoted `\w` words and no other input.
- **Exit paths.** Every path of every brain script still exits 0 and prints nothing or one well-formed injection.
- **No note written by hand.** The session note goes through `bm tool write` and `bm tool edit` only.
- **Hand-checked numbers.** The floor tests state shares worked out by hand, not by the code under test.

## Risks and Mitigations

| Risk | Impact | Mitigation |
|---|---|---|
| The model stops giving a basis, so every fact is held back | High | The facts stay in the session note and the log lists them (P26). The verifier's live extract shows the label on the day of the build |
| A fact Max stated is labelled `proposed` | Medium | It is in the session note and in the open list, and the next extract sees it. The prompt gives one example per value |
| The floor drops the one note that mattered | Medium | Measured on 12 prompts. The title rule (F2) keeps a note named after the prompt's subject. The session brief still carries the project note |
| The second index question makes a prompt slower | Medium | One process, one database open. The verifier times it on the real index with a limit of 150 ms |
| The loop guard's PR changes `README.md` too | Low | A small conflict in one table for whichever PR merges second. No version line is touched here |
| A title with a capital umlaut misses the title rule | Low | The share rule still applies to that note |
