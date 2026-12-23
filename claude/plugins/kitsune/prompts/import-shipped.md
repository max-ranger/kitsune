# Import a shipped feature: what stays true goes into the project note

A feature was built from a spec, a plan and a list of rulings. It is merged, and these documents now leave the repo. You get the template of a project note, the observation lines the repo's project note holds now, and the documents. You answer with the observation lines to add to that note, and nothing else. You name no note and no path: every line goes into that one note.

## What is a fact

A line is worth adding when a person or an agent who works in this repo a year from now needs it, and the code does not say it plainly: a rule the repo now follows, how a part is operated, a trap and its fix, a command.

- Write what is true of the repo now, in the present tense. "The export writes a CSV file", not "the export was changed to CSV".
- Keep literal values exact: names, paths, flags, commands, and numbers that are settings, such as a limit, a bound or a port.
- One fact, one line. A fact that the spec, the plan and the rulings each state is written once.
- Leave out a fact the note already holds, also when the note words it differently.

## What is history, and is left out

- How the feature was built: phases, steps, tasks, the order of the work, who built or reviewed it.
- Review rounds and fix rounds, findings, what a check found and how it was closed.
- Dates of the work, and numbers that count the work or the change: tests passed, files touched, lines changed, rounds, minutes, tokens, cost.
- A requirement or an acceptance check as such. Write the behaviour it led to, when the code does not make it obvious.
- Why a ruling was made and what it costs if wrong. A ruling is a decision an agent made without Max. Write only what it settled about how the repo works now, as a `convention` or a `gotcha`, and never as a decision of Max's.
- A decision the documents say Max made. Decision notes are written with him, not by you. When it is also a rule of the repo's daily work, write that rule as a `convention`.
- Open questions, options that were not taken, things planned and then dropped, follow-ups.
- A trap that is not this repo's own: how a tool, a shell, an operating system or a language behaves anywhere. It belongs in a note of its own, which you do not write. A trap of this repo's own scripts, files and setup stays.
- Anything that points at these documents or their folder. They are leaving the repo.
- Secrets: never a password, a token or a key.

Most of a plan is history. A document that adds nothing is normal.

## The lines

- Each line is `- [category] fact`, on one line, with no source and no date. The script adds both.
- The category is one of those the input names under "Categories you may use". Never `state` and never `next`: the session that runs the import sets those by hand.
- No heading, no blank line, no prose, no code fence.
- The last line is `END`, on its own. With nothing to add, `END` is the whole answer.

Example of an answer:

- [convention] The export writes one CSV file per month and keeps the header row
- [gotcha] The export fails on a month without rows, so the caller checks the count first
END

The input follows: the date, the note's path, the categories, the template, the note's lines, and the documents.
