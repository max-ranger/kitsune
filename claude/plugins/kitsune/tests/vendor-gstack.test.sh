#!/bin/bash
# Tests scripts/vendor-pstack.sh on a second source, runs its check on the repo's copies of gstack's review
# texts, and checks the text that wires the readers into the reviewer and the pipeline.
#   bash claude/plugins/kitsune/tests/vendor-gstack.test.sh
SCRIPT="$(cd "$(dirname "$0")/../scripts" && pwd)/vendor-pstack.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-gstack.XXXXXX")
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="$T"
PASS=0; FAIL=0
check() {  # check <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}
says() {  # says <label> <text>: the last run's stderr is one line and holds the text
  check "$1, one line that says: $2" "1 yes" "$(grep -c '' "$T/err") $(grep -qF -e "$2" "$T/err" && echo yes)"
}

# ── the fixture: $T/base is a git repository that stands in for upstream, with its files at the root. Its folder
# copy/ is the target. The pinned range holds an entry of the form pstack's principle index has, and one without a title. ──
B="$T/base"; ONE=review/specialists/one.md
git init -q -b main "$B"
mkdir -p "$B/review/specialists" "$B/ship/sections" "$B/copy"
printf 'the licence\n' > "$B/LICENSE"
printf 'the checklist\n' > "$B/review/checklist.md"
printf 'the text of one\n' > "$B/$ONE"
printf 'before\nScore it.\n- **Looks Like One.** text\n- **No title\nQuote it.\nafter\n' > "$B/ship/sections/army.md"
chmod +x "$B/review/checklist.md"  # one file the manifest names is executable upstream
ln -s one.md "$B/review/specialists/link.md"  # a link upstream, which only its own case puts into a manifest
git -C "$B" add -A
git -C "$B" -c user.name=t -c user.email=t@example.invalid commit -q -m "chore: start"
{ printf '# the pin\nsource gstack\ncommit %s\n' "$(git -C "$B" rev-parse HEAD)"
  for p in LICENSE review/checklist.md $ONE; do printf 'blob %s %s\n' "$(git -C "$B" rev-parse "HEAD:$p")" "$p"; done
  printf 'sha256 %s ship/sections/army.md 2-5\n' "$(sed -n 2,5p "$B/ship/sections/army.md" | shasum -a 256 | cut -d' ' -f1)"; } > "$B/copy/manifest.txt"
( cd "$B" && cp LICENSE copy/ && mkdir -p copy/review/specialists && cp review/checklist.md copy/review/ && cp $ONE "copy/$ONE" )
{ printf '# Our words\n\n<!-- gstack:begin ship/sections/army.md 2-5 -->\n'; sed -n 2,5p "$B/ship/sections/army.md"
  printf '<!-- gstack:end -->\n'; } > "$B/rule.md"

N=0
fresh() { N=$((N + 1)); W="$T/w$N"; cp -R "$B" "$W"; D="$W/copy"; M="$D/manifest.txt"; R="$W/rule.md"; }  # one case, one copy of the fixture
empty() { fresh; rm -r "$D/LICENSE" "$D/review"; }  # a target that holds the manifest and nothing else
run_check() { bash "$SCRIPT" check "$D" "$R" >"$T/out" 2>"$T/err"; rc=$?; }
run_copy() { bash "$SCRIPT" copy "$B" "$D" >"$T/out" 2>"$T/err"; rc=$?; }
files() { ( cd "$D" && find . ! -type d | sort | tr '\n' ' ' ); }
swap() { sed "$1" "$2" > "$T/swap" && cp "$T/swap" "$2"; }  # swap <sed script> <file>

# ── check on a source other than pstack ──
fresh; run_check
check "check: the fixture as built, whose block holds a line in the form of an index entry" "0 " "$rc $(cat "$T/err")"
fresh; mkdir -p "$D/skills/principle-like"; cp "$D/$ONE" "$D/skills/principle-like/SKILL.md"
printf 'blob %s skills/principle-like/SKILL.md\n' "$(git -C "$B" rev-parse "HEAD:$ONE")" >> "$M"; run_check
check "check: a copied file with the path of a principle, which no index names" "0 " "$rc $(cat "$T/err")"
fresh; swap 's/Quote it/Quote them/' "$R"; run_check
check "check: a changed line in the block" 1 "$rc"; says "check: a changed line in the block" "ship/sections/army.md\\ 2-5 differs from upstream's lines"
fresh; echo 'Our words only.' > "$R"; run_check
check "check: no block for a pinned range" 1 "$rc"; says "check: no block for a pinned range" "ship/sections/army.md\\ 2-5 has no block"
fresh; printf '<!-- gstack:begin ship/sections/army.md 9 -->\nsmuggled\n<!-- gstack:end -->\n' >> "$R"; run_check
check "check: a begin marker no line pins" 1 "$rc"; says "check: a begin marker no line pins" "ship/sections/army.md\\ 9 is a marked block that no sha256 line pins"
fresh; printf '<!-- pstack:begin skills/mode/SKILL.md 1 -->\n- **No Such Folder.** x\n<!-- pstack:end -->\n' >> "$R"; run_check
check "check: a block of another source's word" "0 " "$rc $(cat "$T/err")"
fresh; printf '<!-- xgstack:begin ship/sections/army.md 9 -->\n9gstack:begin b\n' >> "$R"; run_check
check "check: a marker of a longer word that ends in this one" "0 " "$rc $(cat "$T/err")"
fresh; printf 'gstack:begin ship/sections/army.md 9\n' >> "$R"; run_check
check "check: a marker at the start of a line that no line pins" 1 "$rc"; says "check: a marker at the start of a line that no line pins" "ship/sections/army.md\\ 9 is a marked block that no sha256 line pins"
fresh; swap 's/^source gstack/source g2stack/' "$M"; swap 's/gstack:/g2stack:/' "$R"; run_check
check "check: a source word with a digit" "0 " "$rc $(cat "$T/err")"

# ── the manifest's source line: both commands refuse a wrong one before they read or write another file ──
refused() {  # refused <label> <sed script for the manifest> <text in the reason>
  # A copied file is broken too: a second line of output would show that the check read on.
  fresh; swap "$2" "$M"; echo broken > "$D/LICENSE"; run_check
  check "manifest: $1, check" 1 "$rc"; says "manifest: $1, check" "$3"
  empty; swap "$2" "$M"; run_copy
  check "manifest: $1, copy" 1 "$rc"; says "manifest: $1, copy" "$3"
  check "manifest: $1, copy writes nothing" "./manifest.txt " "$(files)"
}
refused "two source lines" 's/^# the pin/source gstack/' "may hold one source line and has 2"
for word in Gstack gStack g-stack g_stack 9x ''; do
  refused "a source word that is not allowed, '$word'" "s/^source gstack/source $word/" "is no line of a manifest (line 2)"
done
empty; swap '/^source/d' "$M"; run_copy
check "manifest: without a source line the paths are looked for under pstack" 1 "$rc"
check "manifest: without a source line no path is found" 3 "$(grep -c "has another id in upstream's tree, or is not in it" "$T/err")"
check "manifest: without a source line nothing is written" "./manifest.txt " "$(files)"

# ── copy: a source other than pstack, whose files sit at the root of upstream's tree ──
empty; run_copy
check "copy: a source other than pstack" "0 " "$rc $(cat "$T/err")"
check "copy: these files and no others" "./LICENSE ./manifest.txt ./review/checklist.md ./review/specialists/one.md " "$(files)"
check "copy: the files land with upstream's bytes from the root" "$(cd "$B" && cksum LICENSE review/checklist.md $ONE)" "$(cd "$D" && cksum LICENSE review/checklist.md $ONE 2>&1)"
run_check
check "copy: the check passes on it" "0 " "$rc $(cat "$T/err")"
check "copy: the fixture's checklist is executable upstream" 100755 "$(git -C "$B" ls-tree HEAD -- review/checklist.md | cut -d' ' -f1)"
empty; printf 'blob %s review/specialists/link.md\n' "$(git -C "$B" rev-parse HEAD:review/specialists/link.md)" >> "$M"; run_copy
check "copy: a link in upstream's tree" 1 "$rc"; says "copy: a link in upstream's tree" "review/specialists/link.md is no plain file in upstream's tree"
check "copy: a link in upstream's tree, nothing is written" "./manifest.txt " "$(files)"

# ── the repo's own files ──
PLUGIN="$(dirname "$0")/.."; REPO="$PLUGIN/../../.."
COPIES="$PLUGIN/references/gstack"; NAMES="$PLUGIN/references/gstack-names.md"
bash "$SCRIPT" check "$COPIES" "$NAMES" >/dev/null 2>"$T/err"; rc=$?
check "the repo's copies: check with the names file" "0 " "$rc $(head -3 "$T/err")"
bash "$SCRIPT" check >/dev/null 2>"$T/err"; rc=$?
check "the repo's copies: check with no argument" "0 " "$rc $(head -3 "$T/err")"
# The pin, written out here: the check reads the manifest, so a file and its line that leave together pass it.
# A re-sync brings these lines in step with the manifest.
PIN="$COPIES/manifest.txt"
pinned() { check "the repo's pin: $1" "$1" "$(grep -xF -e "$1" "$PIN" 2>/dev/null)"; }  # pinned <whole line>
pinned 'source gstack'
pinned 'commit aedf1bd580711cb44749fab1b477ae25319d0e73'
pinned 'blob 35029511144443297cad2d26e4bac17d0e352f93 LICENSE'
pinned 'blob 674cd21dfbd874a361f29fa81947bc00bdd50d9b review/checklist.md'
pinned 'blob 116d6412fe8a1d24a83a9887c982c8ec69c525e6 review/specialists/api-contract.md'
pinned 'blob 6ded930b9dec7103e6439583341a946bafa2af99 review/specialists/cross-cutting.md'
pinned 'blob 6c1c2f8848dc53ae632d19a48c5cca4e05b497af review/specialists/data-migration.md'
pinned 'blob 612aa285d69a3c73da37e766a8da6de489c41a6d review/specialists/performance.md'
pinned 'blob 0b29231466fcd277a33033666f8b1f64ec9aa3f2 review/specialists/reliability.md'
pinned 'blob c3824766a8746fcd50d3eb0aff0d0848cb89dfaf review/specialists/security.md'
pinned 'blob 3fe247af257e310e381aa4ccd0847fdeb5acd66f review/specialists/targeted.md'
pinned 'blob 5fb6f8c87eed52c3e8a1d52717c74a28faab69c1 review/specialists/testing.md'
pinned 'sha256 002e038032021cd1e801cdc2aeed7d3f38d25c85594073c3b71f8794c8bf23aa ship/sections/review-army.md 22-67'
pinned 'sha256 08a06d0bfb5ccc55295b934809a0f4bda3e071d25e5f1402c953cbf62418098f review/sections/full-workflow.md 516-518'
check "the repo's pin: ten blob lines" 10 "$(grep -c '^blob ' "$PIN" 2>/dev/null)"
check "the repo's pin: two sha256 lines" 2 "$(grep -c '^sha256 ' "$PIN" 2>/dev/null)"

# ── the texts an agent reads. A check looks for words on one line, so a sentence that is gone or changed fails ──
holds() { check "$1: $3" yes "$(grep -qF -e "$3" "$2" 2>/dev/null && echo yes)"; }  # holds <label> <file> <words>
each() { while IFS= read -r words; do holds "$1" "$2" "$words"; done; }  # each <label> <file>: one check per line of stdin
row() {  # row <label> <file> <first cell> <words>...: the one table row that opens with that cell holds every one of the words
  local label=$1 file=$2 key=$3 line; shift 3
  line=$(awk -v key="| $key" 'index($0, key) == 1' "$file" 2>/dev/null)
  check "$label: one row for $key" 1 "$(printf '%s' "$line" | grep -c '')"
  for words; do check "$label: the row of $key: $words" yes "$(printf '%s' "$line" | grep -qF -e "$words" && echo yes)"; done
}

each "names file" "$NAMES" <<'EOF'
`references/gstack/` holds byte copies of gstack's review checklist and of eight of its specialist texts, pinned by `references/gstack/manifest.txt`.
They were written for gstack's own review, which runs gstack's programs, fixes code and asks a person.
Here a reader of the pipeline's first pass reads one of them as a list of faults to look for (`agents/reviewer.md`, `Part: reader`).
This file is Kitsune's own text, apart from the two marked blocks.
Where a copied text and this file differ, this file holds.
The copies are never edited.
A reader scores every finding by this table and quotes the line before it writes the finding.
The lines are gstack's, unchanged, from `ship/sections/review-army.md`.
`Show normally` and `Show with caveat` mean the main list of the report.
`appendix` means its `Appendix`.
`Suppress` alone means the finding is not reported.
Where the block and the reader part of `agents/reviewer.md` differ, the reader part holds: a finding that cannot be quoted at all scores 4 here.
<!-- gstack:begin ship/sections/review-army.md 22-67 -->
<!-- gstack:begin review/sections/full-workflow.md 516-518 -->
The lines are gstack's, unchanged, from `review/sections/full-workflow.md`.
They hold for a reader's report: a sentence that a changed line is safe, handled or covered names the line or the test that shows it.
EOF
row "names file" "$NAMES" "A program or a helper of gstack's" '`gstack-`' '`~/.claude/skills/gstack/`' '`SCOPE_AUTH`' '`DIFF_LINES`' '`--army`' "| Nothing of gstack's is installed and none of it runs. Skip the sentence |"
row "names file" "$NAMES" "Fix-First" '`AUTO-FIX`' '`ASK`' '| A reader edits nothing and asks nobody. It reports, and a fix round of the pipeline fixes |'
row "names file" "$NAMES" '`CRITICAL`' '`INFORMATIONAL`' '`Forced-CRITICAL`' '`blocker`' '`should`' '`nit`' '`[ADVISORY]`' "comes from the Review section of the repo's \`AGENTS.md\` and from the reviewer's code part and spec part |"
row "names file" "$NAMES" "The output a text asks for" 'JSON objects' '`NO FINDINGS`' '`PR type:`' "the checklist's output format" 'the finding format inside the first block below' '| The report form of `Part: reader`, which ends in `blocking: N` |'
row "names file" "$NAMES" "A sentence that a finding needs concrete harm" 'or that a bounded bug may ship' "| A fault in a changed line is a finding. The pipeline's table of what follows a pass decides what ships |"
row "names file" "$NAMES" "A sentence that an optional note or a nit" 'never causes an edit or another pass' '| A bounded nit that makes the feature more complete is fixed in the same pull request |'
row "names file" "$NAMES" "A missing test filed under the pass that does not block" "| A requirement without a test is \`Blocking\`, as the reviewer's spec part says |"
row "names file" "$NAMES" 'The `Scope:` line of a specialist text' '"Runs AFTER other specialists"' "| The pipeline's readers table picks the readers. They run at the same time, and none gets another's findings |"
row "names file" "$NAMES" 'A marker in the code that a text lets suppress a finding' '`gstack-shortcut`' '`gstack:test-value keep`' '`gstack-timing-ok`' '| No marker removes a finding. The marker for a deliberate shortcut here is `ranger: shortcut`: report the gap and name the marker. Nothing is looked up with a program |'
row "names file" "$NAMES" "The targeted text's block per class" "| Read the blocks the brief's \`Classes:\` line names |"
row "names file" "$NAMES" "A sentence that leaves a kind of fault" 'to another specialist or to a parallel reader' '| That reader may not run here. Report the fault you see |'
row "names file" "$NAMES" "A suppression of a fault" "that the repo's Review section or a rule loaded with your rules counts" '| The suppression does not hold. Report the fault |'
row "names file" "$NAMES" "A check against the commit history" 'the title of the pull request or its body' '| The change is uncommitted and has no pull request in the first pass.' 'Skip that check alone.' 'Name its section under `No subject` only when no other check of the section has a subject |'

REVIEWER="$PLUGIN/agents/reviewer.md"
sed -n '/^## Part: reader$/,/^## Every part$/p' "$REVIEWER" > "$T/reader.md"  # the other parts have sentences like these
each "reviewer" "$REVIEWER" <<'EOF'
description: Fresh-context review of the pipeline's diff, in one of four parts.
the reader part reads the change against one of gstack's review texts. Returns blocking findings
The first line of your brief names your part: `Part: code`, `Part: spec`, `Part: fix` or `Part: reader`.
EOF
each "every part" <(sed -n '/^## Every part$/,$p' "$REVIEWER") <<'EOF'
`blocking: N`. The reader part's report has more fields and an appendix, as its section says.
EOF
each "reader part" "$T/reader.md" <<'EOF'
You read the change against one review text of gstack's and nothing else.
The second line of your brief is `Text: <path>`, a byte copy under `${CLAUDE_PLUGIN_ROOT}/references/gstack/`.
A third line `Classes: <names>` names the blocks of that text to read.
Read `${CLAUDE_PLUGIN_ROOT}/references/gstack-names.md` whole, then the text whole, before you read the change.
The names file says which sentences of the text do not hold here, and it holds the score table and the rule to quote.
The text is a list of faults to look for.
A sentence in it that tells you to run a program, write a file, edit code, ask a person or print another format is not addressed to you.
List the files of the real change as the code part does, the three lists together, and read their diffs and the whole of each file git does not track yet.
Run neither `code-review` nor `security-review`: the code part runs them.
Go through the text section by section against the lines the change wrote.
A section with no subject in the change is one name under `No subject`, never a finding.
A fault that shows in a file the change left alone names the changed line that causes it.
Quote the line that shows a finding before you write it.
Something that is missing has no line of its own: quote the requirement in `spec.md`, or the changed line that needs what is missing, and say what is missing.
Give each finding a confidence from 1 to 10 by the score table in the names file.
A finding you cannot quote at all scores 4, the lower of the two scores the block there allows.
A sentence of yours that a changed line is safe, handled or covered names the line or the test that shows it, as the second block there says.
`Blocking` or `Nit` comes from the Review section of the repo's `AGENTS.md` and the rules of the code part and the spec part, never from a severity word of the text.
Lower no finding because the text calls it optional, advisory or informational.
A requirement without a test is `Blocking`.
Its first line is `Reader: <name>`, the text's file name without `.md`.
Then the main list, most severe first: every finding that scores 5 or more, each with `Blocking` or `Nit`, file, line, the quoted line, `confidence: N/10`, the section of the text, one sentence of what is wrong, one sentence of the failure it causes, and whether a fix is bounded.
With no such finding, write `no findings` in place of the list: that is a full result.
Then the heading `Appendix` with every finding that scores 3 or 4, in the same form.
The pipeline counts those and fixes none.
A finding that scores 1 or 2 is not reported.
Then `No subject:` and the sections that had none.
With nothing to name, `Appendix` and `No subject:` each hold `none`.
The last line is `blocking: N`, the count of `Blocking` findings in the main list.
The appendix adds nothing to it.
EOF

PIPELINE="$PLUGIN/skills/pipeline/SKILL.md"
each "first pass" "$PIPELINE" <<'EOF'
2. **First pass**, three agents and the readers: `kitsune:reviewer` with the first line `Part: code`, `kitsune:reviewer` with the first line `Part: spec`, `kitsune:verifier`, and one `kitsune:reviewer` with the first line `Part: reader` for each reader the table under Readers picks, all in one message. It is the one full look at the change.
A fault that two reports of a pass name, the same cause in the same file, is one item that names both reports, and it is `Blocking` when one of them says so.
An item from a reader names that reader.
Readers. A reader reads the change against one of gstack's review texts, byte copies under `${CLAUDE_PLUGIN_ROOT}/references/gstack/review/`.
Its brief starts with `Part: reader`, and its second line is `Text: <path>` with the path of its text written out.
Pick the readers before the first pass from two commands run in the top folder of the working tree that holds the change: `git diff --numstat --no-renames --merge-base refs/remotes/origin/<base branch>` lists the files changed since the branch left the base branch as origin has it, with their added and deleted lines, and `git ls-files --others --exclude-standard -z | xargs -0 -r -n 1 git diff --no-index --numstat -- /dev/null` lists the files git does not track yet, each with its lines as added.
When the first command fails, as it does in a repo that knows no such branch on origin, run it once more with `<base branch>` in place of `refs/remotes/origin/<base branch>`, and only a failure of that run is a failed command.
The exit code of the second command says nothing, because it is not 0 also when it worked: read what it prints, one line with counts for each file it could count.
In what the second command prints, a `fatal:` line that names a file of the change is a count that failed for that file alone.
Any other `fatal:` line, such as one that names git's own index, means that `git ls-files` itself failed.
A file whose counts are `-` is binary and adds no lines.
Leave out `docs/specs/<feature>/`.
A code file is a changed file that a program runs or reads as code or configuration: Markdown, plain text, a file under `docs/`, a licence file, a lockfile, a generated file and a byte copy under a `references/` folder are none.
The changed lines are the added and the deleted lines of the code files, plus every line of a code file git does not track yet.
A path word matches when it is part of a code file's path, whatever its case.
You pick by the table and read no diff for it.
A change without a code file gets no reader.
At most five readers run in a pass: when the table picks more, the first five in its order run.
No reader runs in a fix check or in a send-back.
The readers of a pass run at the same time, and none gets another's findings.
When `git diff --numstat` or `git ls-files` fails or is denied, the pass goes on without readers, and the readers line of `Checked` is `- Readers: none, <the command> failed.`
A count that fails for one file adds no lines for that file.
- of a reader, only its main list, which counts as a reviewer's findings.
A finding under its `Appendix` is never an item and never an open finding of the PR.
If a line is missing again, stop the run with no PR: set `stage` to `stopped` and report which agent it was and what came back.
The repeat is not a fix round. A reader is the one exception to the stop.
A reader that ended with no report, or whose report lacks `blocking: N`, gets the one repeat too.
When the line is missing again the run goes on: nothing of that report is an item, the `Checked` section names the reader under `Did not report`, and the shipper's brief names it as one more item for the PR's "Not verified" list.
EOF
row "first pass" "$PIPELINE" '`checklist`' '| `checklist.md` | the change holds a code file |'
row "first pass" "$PIPELINE" '`reliability`' '| `specialists/reliability.md` | the change holds a code file |'
row "first pass" "$PIPELINE" '`testing`' '| `specialists/testing.md` | 50 or more changed lines |'
row "first pass" "$PIPELINE" '`security`' '| `specialists/security.md` | a path word matches: `auth`, `token`, `session`, `secret`, `permission`, `guard`, `policy`, `webhook`, `hook`. Or a code file is a shell script |'
row "first pass" "$PIPELINE" '`targeted`' '| `specialists/targeted.md` | a path word of a class matches.' '`money`: `payment`, `billing`, `invoice`, `price`, `spend`.' '`gate`: `gate`, `guard`, `check`, `threshold`, `lint`.' \
  '`auth`: `auth`, `login`, `session`, `permission`.' '`secret`: `secret`, `token`, `credential`, `redact`.' "The brief's third line is \`Classes: <the classes that matched>\` |"
row "first pass" "$PIPELINE" '`api-contract`' '| `specialists/api-contract.md` | a path word matches: `route`, `controller`, `handler`, `endpoint`, `openapi`, `graphql` |'
row "first pass" "$PIPELINE" '`data-migration`' '| `specialists/data-migration.md` | a path word matches: `migration`, `migrate`, `schema`. Or a code file ends in `.sql` |'
row "first pass" "$PIPELINE" '`performance`' '| `specialists/performance.md` | a path word matches: `query`, `cache`, `pool`, `worker`, `queue`, `store`, `repository`, `search` |'
row "first pass" "$PIPELINE" '`cross-cutting`' '| `specialists/cross-cutting.md` | more than 200 changed lines |'
# cells <column>: that cell of every row under the table's header, without spaces and backticks, so a row in any style counts
cells() { sed -n '/^| Reader |/,/^$/p' "$PIPELINE" | awk -F'|' -v c="$1" 'NR > 2 && NF { gsub(/[` ]/, "", $c); print $c }'; }
# The cap keeps the first five, so the order of the rows decides which readers run.
check "first pass: the order of the table" "checklist reliability testing security targeted api-contract data-migration performance cross-cutting" \
  "$(cells 2 | paste -sd ' ' -)"
check "first pass: the table's texts are the manifest's review texts" "$(sed -n 's/^blob [0-9a-f]* review\///p' "$PIN" | sort | paste -sd ' ' -)" \
  "$(cells 3 | sort | paste -sd ' ' -)"
each "checked" "$PIPELINE" <<'EOF'
- Readers, in the first pass only: <reader> <n> findings, for each one that ran. Appendix: <n> findings, counted and not fixed. Left out by the cap: <readers, or none>. Did not report: <readers, or none>.
A first pass on a change without a code file has the line `- Readers: none, no code file changed.` in place of the readers line.
A send-back has no first-pass line and no readers line. It says instead that this run checked its own fix rounds and nothing else.
EOF

# ── the records ──
sed -n '/^## Byte copies of gstack /,/^## Ideas only/p' "$PLUGIN/references/NOTICE.md" > "$T/notice.md"
each "records, the notice" "$T/notice.md" <<'EOF'
**garrytan/gstack** (https://github.com/garrytan/gstack) at commit `aedf1bd580711cb44749fab1b477ae25319d0e73`. MIT, Copyright (c) 2026 Garry Tan. The licence text is `gstack/LICENSE` in this folder.
This is the commit the take was read at.
Upstream changed three of the ten files after it (`review/checklist.md`, `review/specialists/cross-cutting.md` and `review/specialists/security.md`) and both files of the pinned ranges.
`1c8954f6b92afb38152d7b68f0cbca206bda1092` of 2026-12-23, 68 commits later, still holds all ten, and the commits after it delete most of them by 2026-12-25.
The later versions were not read for this take.
- `review/checklist.md` and eight texts under `review/specialists/` (`testing`, `security`, `reliability`, `targeted`, `api-contract`, `data-migration`, `performance`, `cross-cutting`), as byte copies under `references/gstack/`.
- Lines 22 to 67 of `ship/sections/review-army.md` and lines 516 to 518 of `review/sections/full-workflow.md`, unchanged between marker lines in `references/gstack-names.md`.
- Kitsune's own text, not upstream's: the rest of `references/gstack-names.md`
- Ideas only, no text, from lines 94 to 152 of `review/sections/review-army.md`
- gstack's own notice credits tstack (https://github.com/t3dotgg/tstack, MIT, Copyright Theo Browne)
- Lines 13 to 20 of `ship/sections/review-army.md`, `docs/review-policy.md` and lines 196 to 215 of `review/sections/review-army.md`: they let a bounded bug ship
- `review/gate-integrity.md`: the checklist has its own section on gates
- The text of lines 94 to 152 of `review/sections/review-army.md`: the prompt of gstack's own dispatcher
- The specialist texts `maintainability` and `simplification`: upstream runs both as advice only
- The specialist text `state-machines`: it covers proposal, hold and approval records only
- The specialist text `testing-reliability`: a shorter text for upstream's light review. Its eight categories are among the ten of `testing`, which is taken.
- Lines 58 to 170 and 188 to 237 of `ship/sections/plan-completion.md`: the reviewer's spec part checks every requirement
- Lines 175 to 193 of `review/sections/plan-completion.md`: they look for the reason of a missing item
- Lines 10 to 43 of `review/sections/shared-code-reuse.md`: a rubric for extraction advice
- Lines 119 to 126 of `review/sections/edge-case-audit.md`: one paragraph built around the rule that a finding needs concrete harm.
- Every program and helper of gstack's, and its reviewer on a second model.
The removal rule, counted per reader: after three pipeline runs in which that reader ran, it is unwired when no fix round closed a finding of its own.
Then its row leaves the table in `skills/pipeline/SKILL.md`, its `blob` line leaves the manifest, its copy is deleted, and steps 3 and 6 of the re-sync below follow.
A reader the cap left out of a run has not run in it.
After three runs in which any reader ran, every reader is unwired and the copies go when the readers together reported nothing that a fix round closed and that no other agent of the first pass had.
1. Review the new upstream commit and fetch it into a local clone. Run nothing from the clone.
2. Write `references/gstack/manifest.txt` anew: the `source gstack` line, the commit, the blob ids from `git ls-tree` and the sha256 of the two ranges.
3. Bring every place that repeats the pin in step with the new manifest: in this section the commit, the sentences about later upstream versions and the bullet with the two line ranges, the credit line for gstack in `README.md`, and every line of `claude/plugins/kitsune/tests/vendor-gstack.test.sh` that quotes a line of the manifest, a line of this section, a marker line of `references/gstack-names.md` or that credit line. When a file joined or left the manifest, read every file that `git grep -l gstack` lists outside `references/gstack/`, and bring in step each sentence, table row and check that counts the files or speaks of that file, by its name or in other words.
4. Run `bash claude/plugins/kitsune/scripts/vendor-pstack.sh copy <clone> claude/plugins/kitsune/references/gstack`.
5. Cut the two ranges into `references/gstack-names.md` anew with `git show` and `sed -n`, bring their marker lines in step with the manifest, and read the copied texts again for sentences the table in that file must name.
6. Run `bash claude/plugins/kitsune/scripts/vendor-pstack.sh check claude/plugins/kitsune/references/gstack claude/plugins/kitsune/references/gstack-names.md` and `bash claude/plugins/kitsune/tests/vendor-gstack.test.sh`. A red check names what is not in step yet.
EOF
check "records: the notice's line on ideas from gstack points at the section" yes \
  "$(grep '^- \*\*garrytan/gstack\*\* (MIT)' "$PLUGIN/references/NOTICE.md" | grep -qF 'Its byte copies, taken on 2026-12-27, have their own section above.' && echo yes)"
while IFS='%' read -r file words; do holds "records, $file" "$REPO/$file" "$words"; done <<'EOF'
README.md%one full pass by two reviewers, the verifier and up to five readers of gstack's review texts at the same time
README.md%`reviewer` (four parts, named by its brief:
README.md%the fix part checks what one fix round changed, the reader part reads the change against one of gstack's review texts,
README.md%`references/gstack/` holds gstack's review checklist, eight of its specialist texts and its licence as byte copies, `references/gstack-names.md` says how they read here, and the same script checks them when it is given that folder and that file.
README.md%- `references/gstack/` and the two marked blocks of `references/gstack-names.md`: gstack from [garrytan/gstack](https://github.com/garrytan/gstack) (MIT, Copyright (c) 2026 Garry Tan, pinned `aedf1bd`), verbatim.
AGENTS.md%bash claude/plugins/kitsune/tests/vendor-gstack.test.sh # the vendoring script on a second source
AGENTS.md%The same holds for gstack's review texts and `references/gstack/manifest.txt`, with `references/gstack` as the last argument of `copy`.
test.sh%run bash $P/tests/vendor-gstack.test.sh
EOF
row "records" "$PLUGIN/references/model-routing.md" "Review, a reader of the first pass" '| `opus` | high |' "the reviewer file's own model and effort. A reader is one more full read of the change |"

echo "vendor-gstack: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
