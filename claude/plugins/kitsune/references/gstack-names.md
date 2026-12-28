# gstack's review texts, as they read here

`references/gstack/` holds byte copies of gstack's review checklist and of eight of its specialist texts, pinned by `references/gstack/manifest.txt`. They were written for gstack's own review, which runs gstack's programs, fixes code and asks a person. Here a reader of the pipeline's first pass reads one of them as a list of faults to look for (`agents/reviewer.md`, `Part: reader`). This file is Kitsune's own text, apart from the two marked blocks. Where a copied text and this file differ, this file holds. The copies are never edited.

## What does not hold here

| In the texts | Here |
|---|---|
| A program or a helper of gstack's (a name that starts with `gstack-`, a path under `~/.claude/skills/gstack/`), a value such as `SCOPE_AUTH` or `DIFF_LINES`, a flag such as `--army` | Nothing of gstack's is installed and none of it runs. Skip the sentence |
| Fix-First, `AUTO-FIX`, `AUTO-FIXED`, `ASK`, a fix that is applied, a question to the user | A reader edits nothing and asks nobody. It reports, and a fix round of the pipeline fixes |
| `CRITICAL`, `INFORMATIONAL`, `Forced-CRITICAL`, `blocker`, `should`, `nit`, `[ADVISORY]`, Pass 1 and Pass 2, the sections on severity | They order the text. `Blocking` or `Nit` comes from the Review section of the repo's `AGENTS.md` and from the reviewer's code part and spec part |
| The output a text asks for: JSON objects, `NO FINDINGS`, a first line `PR type:`, the checklist's output format, the finding format inside the first block below | The report form of `Part: reader`, which ends in `blocking: N` |
| A sentence that a finding needs concrete harm before it counts, or that a bounded bug may ship | A fault in a changed line is a finding. The pipeline's table of what follows a pass decides what ships |
| A sentence that an optional note or a nit never causes an edit or another pass | A bounded nit that makes the feature more complete is fixed in the same pull request |
| A missing test filed under the pass that does not block | A requirement without a test is `Blocking`, as the reviewer's spec part says |
| The `Scope:` line of a specialist text, "Always-on", "Runs AFTER other specialists" | The pipeline's readers table picks the readers. They run at the same time, and none gets another's findings |
| A marker in the code that a text lets suppress a finding: `gstack-shortcut`, `gstack:test-value keep`, `gstack-timing-ok` | No marker removes a finding. The marker for a deliberate shortcut here is `ranger: shortcut`: report the gap and name the marker. Nothing is looked up with a program |
| The targeted text's block per class | Read the blocks the brief's `Classes:` line names |
| A sentence that leaves a kind of fault to another specialist or to a parallel reader | That reader may not run here. Report the fault you see |
| A suppression of a fault that the repo's Review section or a rule loaded with your rules counts | The suppression does not hold. Report the fault |
| A check against the commit history, the title of the pull request or its body | The change is uncommitted and has no pull request in the first pass. Skip that check alone. Name its section under `No subject` only when no other check of the section has a subject |

## Scoring a finding

A reader scores every finding by this table and quotes the line before it writes the finding. The lines are gstack's, unchanged, from `ship/sections/review-army.md`. `Show normally` and `Show with caveat` mean the main list of the report. `appendix` means its `Appendix`. `Suppress` alone means the finding is not reported. Where the block and the reader part of `agents/reviewer.md` differ, the reader part holds: a finding that cannot be quoted at all scores 4 here.

<!-- gstack:begin ship/sections/review-army.md 22-67 -->
| Score | Meaning | Display rule |
|-------|---------|-------------|
| 9-10 | Verified by reading specific code. Concrete bug or defect demonstrated. | Show normally |
| 7-8 | High confidence pattern match. Very likely correct. | Show normally |
| 5-6 | Moderate. Could be a false positive. | Show with caveat: "Medium confidence, verify this is actually an issue" |
| 3-4 | Low confidence. Pattern is suspicious but may be fine. | Suppress from main report. Include in appendix only. |
| 1-2 | Speculation. | Suppress. If a catastrophic risk is suspected, read the code and verify a reachable path first before reporting (only report at CRITICAL severity once verified). |

**Finding format:**

\`[CRITICAL|INFORMATIONAL] (confidence: N/10) file:line — description\`

Example:
\`[CRITICAL] (confidence: 9/10) app/models/user.rb:42 — SQL injection via string interpolation in where clause\`
\`[INFORMATIONAL] (confidence: 5/10) app/controllers/api/v1/users_controller.rb:18 — Possible N+1 query, verify with production logs\`

### Pre-emit verification gate

1. **Quote the specific code line that motivates the finding** — file:line plus
   the verbatim text of the line(s) that triggered it. If the finding is "field
   X doesn't exist on model Y", quote the lines of class Y where the field
   would live. If "dict.get() might return None", quote the dict initialization.
   If "race condition between A and B", quote both A and B.

2. **If you cannot quote the motivating line(s), the finding is unverified.**
   Force its confidence to 4-5. Use 4 when it should be suppressed from the main
   report; use 5 only when it belongs in the report with the medium-confidence
   caveat. Never invent speculative confidence 7+.

**Framework-meta nudge:** When the symbol is generated by a framework
metaclass, descriptor, ORM Meta inner-class, or migration history (Django
`Meta`, Rails `has_many`/`scope`, SQLAlchemy `relationship`/`Column`,
TypeORM decorators, Sequelize `init`/`belongsTo`, Prisma generated client),
quote the meta-construct (the `Meta` block, the migration, the decorator,
the schema file) instead of expecting the literal name in the class body.
The verification is "I read the source that creates this symbol", not "I
grep'd for the name and didn't find it."

False-positive classes the gate catches:

| FP class | Why the gate catches it |
|---|---|
| "field doesn't exist on model" | Requires quoting the model class body or Meta; the field's absence becomes obvious |
| "dict.get() might be None" | Requires quoting the dict initialization (e.g. Django form's `cleaned_data` is `{}`-initialized) |
| "save() might lose fields" | Requires quoting the ORM signature or model definition |
| "update_fields might miss X" | Requires quoting the field set; if X doesn't exist, the FP is self-evident |
<!-- gstack:end -->

## A claim that something is safe

The lines are gstack's, unchanged, from `review/sections/full-workflow.md`. They hold for a reader's report: a sentence that a changed line is safe, handled or covered names the line or the test that shows it.

<!-- gstack:begin review/sections/full-workflow.md 516-518 -->
Before final output, cite the line proving a safety claim, read and cite any
handling code you rely on, and name the test file and method for coverage claims.
Verify claims or flag them as unknown; "this looks fine" is not evidence.
<!-- gstack:end -->
