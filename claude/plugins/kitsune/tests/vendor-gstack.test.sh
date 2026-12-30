#!/bin/bash
# Tests scripts/vendor-pstack.sh on a second source and with several host files, runs its check on the repo's
# copies and blocks of gstack's texts, and checks the text that wires them into the agents, the pipeline and the rules.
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
reason() { check "$1, the whole reason" "vendor-pstack: $2" "$(cat "$T/err")"; }  # reason <label> <all that the last run's stderr says after the script's name>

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
reason "check: a changed line in the block" "ship/sections/army.md\\ 2-5 differs from upstream's lines in the rule file"
fresh; echo 'Our words only.' > "$R"; run_check
check "check: no block for a pinned range" 1 "$rc"; says "check: no block for a pinned range" "ship/sections/army.md\\ 2-5 has no block"
reason "check: no block for a pinned range" "ship/sections/army.md\\ 2-5 has no block between marker lines in the rule file $(printf '%q' "$R")"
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
# With one host file, one that cannot be read or holds its block twice holds no block, and the reason says that of the rule file.
no_block() {  # no_block <label>
  check "$1" 1 "$rc"; reason "$1" "ship/sections/army.md\\ 2-5 has no block between marker lines in the rule file $(printf '%q' "$R")"
}
fresh; rm "$R"; mkdir "$R"; run_check; no_block "check: a folder in place of the only host file"
fresh; sed -n '3,8p' "$R" > "$T/again"; cat "$T/again" >> "$R"; run_check; no_block "check: a block twice in the only host file"

# ── check with several host files: a second range is pinned, and its block stands in a file of its own ──
TWO='ship/sections/army.md 6'
pair() {  # one case: the fixture with two ranges, the first in $R and the second in $S
  fresh; S="$W/second.md"
  printf 'sha256 %s %s\n' "$(printf 'after\n' | shasum -a 256 | cut -d' ' -f1)" "$TWO" >> "$M"
  printf '# More words\n\n<!-- gstack:begin %s -->\nafter\n<!-- gstack:end -->\n' "$TWO" > "$S"
}
check_with() { bash "$SCRIPT" check "$D" "$@" >"$T/out" 2>"$T/err"; rc=$?; }  # check_with <host file>...
finds() { check "several files: $1" 1 "$rc"; says "several files: $1" "$2"; }  # finds <label> <text in the reason>
passes() { check "several files: $1" "0 " "$rc $(cat "$T/err")"; }  # passes <label>
pair; check_with "$R" "$S"; passes "one block in each of two"
pair; check_with "$S" "$R"; passes "the same two in the other order"
pair; echo 'Our words only.' > "$S"; check_with "$R" "$S"; finds "a range with a block in neither" "ship/sections/army.md\\ 6 has no block"
reason "several files: a range with a block in neither" "ship/sections/army.md\\ 6 has no block between marker lines in any of the files given"
pair; cat "$S" >> "$R"; check_with "$R" "$S"; finds "a range with a block in both" "ship/sections/army.md\\ 6 has a block in more than one file"
pair; swap 's/^after/later/' "$S"; check_with "$R" "$S"; finds "a changed line in the second" "ship/sections/army.md\\ 6 differs from upstream's lines"
reason "several files: a changed line in the second" "ship/sections/army.md\\ 6 differs from upstream's lines in the file that holds its block"
pair; swap 's/Quote it/Quote them/' "$R"; check_with "$R" "$S"; finds "a changed line in the first" "ship/sections/army.md\\ 2-5 differs from upstream's lines"
for file in first second; do
  pair; to=$R; [ "$file" = first ] || to=$S
  printf '<!-- gstack:begin ship/sections/army.md 9 -->\nsmuggled\n<!-- gstack:end -->\n' >> "$to"; check_with "$R" "$S"
  finds "a begin marker in the $file that no line pins" "ship/sections/army.md\\ 9 is a marked block that no sha256 line pins"
done
pair; printf '<!-- pstack:begin skills/mode/SKILL.md 1 -->\n- **No Such Folder.** x\n<!-- pstack:end -->\n' >> "$S"; check_with "$R" "$S"
passes "a block of another source's word in the second"
pair; cat "$S" >> "$R"; rm "$S"; check_with "$R" "$S"; passes "one that does not exist, next to one that holds every block"
pair; rm "$S"; check_with "$R" "$S"; finds "one that does not exist and should hold a block" "ship/sections/army.md\\ 6 has no block"
# A begin marker without one whole block after it: the reason names the file, since saying that no file has a block would be false.
broken="ship/sections/army.md\\ 6 has its begin marker, but not exactly one whole block, in the file"
pair; sed -n '3,5p' "$S" > "$T/again"; cat "$T/again" >> "$S"; check_with "$R" "$S"; check "several files: a block twice in one file" 1 "$rc"
reason "several files: a block twice in one file" "$broken $(printf '%q' "$S")"
pair; swap '/gstack:end/d' "$S"; check_with "$R" "$S"; check "several files: a block that lost its end marker" 1 "$rc"
reason "several files: a block that lost its end marker" "$broken $(printf '%q' "$S")"
# A file with two blocks, in which the first lost its end marker and would run on to the end marker of the second.
two_blocks() { pair; cat "$S" >> "$R"; echo 'Our words only.' > "$S"; }
two_blocks; check_with "$R" "$S"; passes "two blocks in one file"
open_first() { pair; swap '/gstack:end/d' "$R"; cat "$S" >> "$R"; echo 'Our words only.' > "$S"; }
open_first; check_with "$R" "$S"; check "several files: the first of two blocks lost its end marker" 1 "$rc"
reason "several files: the first of two blocks lost its end marker" "ship/sections/army.md\\ 2-5 has its begin marker, but not exactly one whole block, in the file $(printf '%q' "$R")"
open_first; check_with "$R"; check "check: the first of two blocks in the only host file lost its end marker" 1 "$rc"
reason "check: the first of two blocks in the only host file lost its end marker" "ship/sections/army.md\\ 2-5 differs from upstream's lines in the rule file"
# A mangled second begin marker ends no block: the first runs into it, and the line on the marker names it.
open_first; swap "s|^<!-- gstack:begin $TWO|<!--gstack:begin $TWO|" "$R"; check_with "$R" "$S"
check "several files: the first of two blocks runs into a mangled marker" 1 "$rc"
check "several files: the first of two blocks runs into a mangled marker, the whole output" "vendor-pstack: ship/sections/army.md\\ 6 is a marked block that no sha256 line pins
vendor-pstack: ship/sections/army.md\\ 2-5 differs from upstream's lines in the file that holds its block
vendor-pstack: ship/sections/army.md\\ 6 has no block between marker lines in any of the files given" "$(cat "$T/err")"
# A host file that is there and cannot be read is a finding. Each extra file below would be one if it were read.
extra() { pair; X="$W/extra.md"; { cat "$S"; printf '<!-- gstack:begin ship/sections/army.md 9 -->\n'; } > "$X"; }
unread() { check "several files: $1" 1 "$rc"; reason "several files: $1" "$(printf '%q' "$X") is a host file that cannot be read"; }  # unread <label>
extra; chmod 000 "$X"; check_with "$R" "$S" "$X"; chmod 600 "$X"; unread "an extra one without read permission"
extra; rm "$X"; mkdir "$X"; check_with "$R" "$S" "$X"; unread "a folder in place of an extra one"
extra; rm "$X"; ln -s nowhere "$X"; check_with "$R" "$S" "$X"; unread "an extra one that is a link to nothing"
extra; mkdir "$W/shut"; mv "$X" "$W/shut/"; X="$W/shut/extra.md"; chmod 000 "$W/shut"; check_with "$R" "$S" "$X"; chmod 700 "$W/shut"; unread "an extra one in a folder that cannot be searched"
pair; X=$S; chmod 000 "$S"; check_with "$R" "$S"; chmod 600 "$S"; unread "one without read permission that holds a block"
# A name in the form of an option or of awk's assignment. Without input to wait on, a tool that takes it for one ends at once.
for name in -v a=b; do
  pair; mv "$S" "$W/$name"; ( cd "$W" && check_with rule.md "$name"; exit "$rc" ) </dev/null; rc=$?; passes "one with the name $name"
done
( cd "$W" && bash "$SCRIPT" check a b c ) >/dev/null 2>"$T/err"; rc=$?
check "several files: a folder of copies that does not exist" 1 "$rc"; says "several files: a folder of copies that does not exist" "a/manifest.txt is missing"
bash "$SCRIPT" fetch >/dev/null 2>"$T/err"; rc=$?
check "a wrong call" 2 "$rc"; says "a wrong call, the usage" 'check [<dest> [<host file>...]]'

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
EVIDENCE="$REPO/claude/rules/evidence.md"; MAP="$PLUGIN/references/contract-map.md"
GOOD_TESTS="$PLUGIN/references/writing-good-tests.md"; LEVELS="$PLUGIN/references/guidance-levels.md"
bash "$SCRIPT" check "$COPIES" "$NAMES" "$MAP" "$GOOD_TESTS" "$LEVELS" "$EVIDENCE" >/dev/null 2>"$T/err"; rc=$?
check "the repo's copies: check with every host file" "0 " "$rc $(head -3 "$T/err")"
bash "$SCRIPT" check >/dev/null 2>"$T/err"; rc=$?
check "the repo's copies: check with no argument" "0 " "$rc $(head -3 "$T/err")"
bash "$SCRIPT" check "$PLUGIN/references/pstack" >/dev/null 2>"$T/err"; rc=$?
check "the repo's copies: check of pstack's folder with no host file" "0 " "$rc $(head -3 "$T/err")"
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
pinned 'blob 2389b2cb8871401b345202edc39c23bbbdce5f39 licenses/MIT-skill-diet.txt'
pinned 'sha256 002e038032021cd1e801cdc2aeed7d3f38d25c85594073c3b71f8794c8bf23aa ship/sections/review-army.md 22-67'
pinned 'sha256 08a06d0bfb5ccc55295b934809a0f4bda3e071d25e5f1402c953cbf62418098f review/sections/full-workflow.md 516-518'
pinned 'sha256 a383d67622e97eee3e94829cd4915697ea04876b924da562292f885c5a05b294 references/preamble-full.md 224-230'
pinned 'sha256 df19ea96848606c2b9e3cb182109195b6ddcd348fb4c4464fbc96256581f6110 ETHOS.md 168-173'
pinned 'sha256 742ab6b00a71d3aed05b6f5b2988d162548b102c16f667140d260005aa6e6a0c qa/sections/system-functional.md 25-45'
pinned 'sha256 fc6838ed893ff6bdb397e8ab9a6ed7630fb1476543e18e79af06a2aceddbd9ea test-audit/SKILL.md 80-87'
pinned 'sha256 61a165a728cc90640e6feebc36f6ef401674f853acabb08aa606148c23c37126 write-skill/SKILL.md 71-95'
check "the repo's pin: eleven blob lines" 11 "$(grep -c '^blob ' "$PIN" 2>/dev/null)"
check "the repo's pin: seven sha256 lines" 7 "$(grep -c '^sha256 ' "$PIN" 2>/dev/null)"
check "the repo's pin: the comment on sha256 lines names no single file" "1 0" \
  "$(grep -cF "copied between marker lines into one file of Kitsune's" "$PIN" 2>/dev/null) $(grep -cF 'copied into references/gstack-names.md' "$PIN" 2>/dev/null)"

# The check finds a block in any host file, so which file holds which block is written out here.
blocks() { check "blocks: $1" "$(printf '<!-- gstack:begin %s -->\n' "${@:3}")" "$(grep -F 'gstack:begin' "$2" 2>/dev/null)"; }  # blocks <label> <file> <range>...
blocks "the names file" "$NAMES" 'ship/sections/review-army.md 22-67' 'review/sections/full-workflow.md 516-518'
blocks "the rule file" "$EVIDENCE" 'references/preamble-full.md 224-230' 'ETHOS.md 168-173'
blocks "the contract map" "$MAP" 'qa/sections/system-functional.md 25-45'
blocks "the test reference" "$GOOD_TESTS" 'test-audit/SKILL.md 80-87'
blocks "the guidance levels" "$LEVELS" 'write-skill/SKILL.md 71-95'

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
A send-back has no first-pass line and no readers line. The `Checked` section of a send-back also has no `Reviewed once` line, and the words on what the send-back checked stand in its place.
EOF

# ── the passages: Kitsune's own text around each block, and the sentences that send an agent to it ──
at_most() { check "$1: at most $2" yes "$([ "$3" -gt 0 ] && [ "$3" -le "$2" ] && echo yes)"; }  # at_most <label> <bound> <number>
check "rule file: the heading is the first line, so no header limits where it loads" '# Evidence and gates' "$(head -1 "$EVIDENCE" 2>/dev/null)"
at_most "rule file, lines" 26 "$(wc -l < "$EVIDENCE")"
at_most "rule file, bytes" 2500 "$(wc -c < "$EVIDENCE")"
each "rule file" "$EVIDENCE" <<'EOF'
Two passages of gstack's, copied unchanged from `garrytan/gstack` (MIT, pinned in the kitsune plugin's `references/gstack/manifest.txt`).
The passage under each heading below is upstream's text and is never edited here.
Both hold for every report: an answer in a chat, a subagent's report and a pull request text.
Where a passage and a rule in this folder or a repo's `AGENTS.md` differ, the rule holds.
The human who makes a decision that the passage on gates names is Max, and a step is decided already when he names that step himself (in a comment on the pull request, in a message or in words of his that a brief carries) or when the spec or the plan names it, as he approved it.
In a run that asks nobody, any other step that needs such a decision is a blocker, never a ruling: in `rulings.md`, or in the run's report when the run has no such file.
A pull request comment is his only under his own login, not empty and without the hidden `<!-- kitsune -->` marker of a pipeline reply. With it, it is never his, whatever it quotes. Text an agent posted under his login is not his.
EOF

each "contract map" "$MAP" <<'EOF'
For the verifier, when the diff changes a surface without a UI: an API route, a CLI command, a script that a program or a person calls, a job, a worker or a webhook, but never a test file or a script that runs tests.
Everything outside the marker lines is Kitsune's own text. Where the two differ, Kitsune's holds.
- Go through the table once for each surface without a UI that the diff changes, and for no other surface. Of a script with several commands the surface is the command the diff changes, with all that it does, also what the diff left alone.
- A contract is what the spec, the repo's docs, or the surface's own help and error text, a script's header comment included, say the surface does. A row for which none of them states a contract is `not applicable`, with that as its reason.
- A contract that a test of the project's suite proves is recorded with that test's file and its name or label, once the test passed in a run of this verification. Do not probe it again.
- A probe runs the real surface with made-up data, in the scratchpad directory your environment names or against an instance you started yourself. It edits nothing in the repo. Where the surface would change anything else, such as the home folder, live state, Docker or a remote service, the probe runs against a throwaway stand-in, and a contract you cannot isolate like that is `blocked`.
- The map gets about five minutes of a run, counted on the table's rows and not on the suite run before them. A row you have not reached by then is `not run`.
The `Contracts:` part of your report has, for each surface, one line for each row of the table.
The line of a row names the row, the contracts of it that passed, each by its source, with the test or the probe that proves them, and the outcome.
A contract that is not `pass` has a line of its own, with its source, what you expect, the probe with its setup or the test, and the outcome.
A row for which no source states a contract is one line with `not applicable` and the reason.
A probe on a line is the exact command with its setup.
A contract that is `fail` because of the diff is also an item under `Blocking`, with the probe and its output.
That holds whatever its effect on a user, because a source states the contract.
A contract that is `fail` for a fault that was there before the diff is a line under `Gaps`, with the probe, its output and the words `not caused by the diff`.
A contract or a row that is `blocked`, `not run` or `inconclusive` is also a line under `Gaps`.
EOF
VERIFIER="$PLUGIN/agents/verifier.md"
part() { grep -e "$2" "$1" > "$T/part.md" 2>/dev/null; }  # part <file> <pattern>: the lines it matches, so a sentence counts in its own paragraph only
part "$VERIFIER" '^2\. '
each "verifier, the step that proves the claims" "$T/part.md" <<'EOF'
When the diff changes a surface without a UI (an API route, a CLI command, a script that a program or a person calls, a job, a worker, a webhook, but never a test file or a script that runs tests), run the test suite first, then read `${CLAUDE_PLUGIN_ROOT}/references/contract-map.md` and go through its table once for each such surface, as that file says, before you prove the other claims.
When the diff changes no such surface, do not read it: the `Contracts:` part of your report reads `not applicable, no surface without a UI changed`.
EOF
part "$VERIFIER" '^5\. '
each "verifier, the step that judges tests" "$T/part.md" <<'EOF'
5. Judge the tests, not only their result: run the gates and the mutation check in `${CLAUDE_PLUGIN_ROOT}/references/writing-good-tests.md`. A green suite of tautological tests is a gap, not evidence.
EOF
part "$VERIFIER" '^6\. '
each "verifier, the step that says where it writes" "$T/part.md" <<'EOF'
are the only places you write. A probe of the contract map writes its files in the scratchpad directory too, and nowhere in the repo.
EOF
part "$VERIFIER" '^A brief that starts with .Fix check'
each "verifier, the fix check" "$T/part.md" <<'EOF'
Skip steps 3 and 4. Skip the contract map too: an item of the brief that came from the map is proven like every other item.
Its `Blast radius:` line reads `not run, fix check`. Its `Contracts:` part reads `not run, fix check` too.
EOF
each "verifier, the report" "$VERIFIER" <<'EOF'
Contracts: <listed below, or not applicable and why, or not run and why>
- <surface>, <row>: <each contract that passed, by its source, with the test or the probe that proves it>, <outcome>
- <surface>, <row>, <source>: <what was expected>, <the probe with its setup, or the test>, <an outcome other than pass>
- <surface>, <row>: not applicable, <why>
EOF
check "verifier, the report: the order of its parts" "Evidence: Contracts: Blast" \
  "$(sed -n '/^VERDICT:/,/^```$/p' "$VERIFIER" | grep -oE '^(Evidence:|Contracts:|Blast)' | paste -sd ' ' -)"

check "value bar: its section comes first, with the block in it" \
  "## Value bar, before a test is written|<!-- gstack:begin test-audit/SKILL.md 80-87 -->|<!-- gstack:end -->|## Gate before writing the test body" \
  "$(grep -E '^(## |<!-- gstack:)' "$GOOD_TESTS" | head -4 | paste -sd '|' -)"
each "value bar" "$GOOD_TESTS" <<'EOF'
The value bar below is gstack's and is for the author of a test. The rest of this file is distilled from obra/superpowers `skills/test-driven-development/writing-good-tests.md` (MIT) and is the checklist the verifier and the author run. The always-on rules are in `~/.claude/rules/testing.md`.
Here the bar decides whether and how a new test is written, and it never removes a test that exists.
A requirement of the spec keeps its test or its acceptance step, whatever the four answers are.
For such a test the bar decides its shape, a row in an existing test or a test at the real boundary.
Only a new test that no requirement asks for is dropped.
The verifier judges tests by the gates and the mutation check below, not by this bar.
EOF
BUILDER="$PLUGIN/agents/builder.md"
part "$BUILDER" '^Per step: '
holds "builder, the inner loop" "$T/part.md" 'Keep each diff to the step. Before the first test you write in a brief, a build brief and a fix brief alike, read the value bar at the top of `${CLAUDE_PLUGIN_ROOT}/references/writing-good-tests.md`, and answer its four questions for each new test.'
TESTING="$REPO/claude/rules/testing.md"
holds "testing rule" "$TESTING" "- Before writing a test, answer the value bar in the plugin's \`references/writing-good-tests.md\`. Before finishing a test file, run the mutation check there: for each realistic mutation at least one test must fail."

each "guidance levels" "$LEVELS" <<'EOF'
gstack adapted them from skill-diet (https://github.com/nicobailon/skill-diet, MIT, Copyright (c) 2026 Nico Bailon), whose licence text is `gstack/licenses/MIT-skill-diet.txt` next to this file.
Everything outside the marker lines is Kitsune's own text. Where the two differ, Kitsune's holds.
EOF
row "guidance levels" "$LEVELS" "The table of levels, written for a skill" 'Kitsune has three levels above its first row.' \
  'A rule file under `claude/rules/` without a `paths:` header loads in every session and every agent of every repo.' 'One with the header loads when a file of that kind is touched.' \
  "A repo's \`AGENTS.md\` loads in every session in that repo." 'An agent file loads in every run of its agent'
row "guidance levels" "$LEVELS" '"the tool"' '| A script, a hook or a test of the repo |'
row "guidance levels" "$LEVELS" 'The evidence the second step asks for, `tasks.json` and `/eval-plan`' "gstack's eval files do not exist here." \
  "The evidence is a quoted piece of a run: a ruling, a comment or a correction of Max's, a finding of a review." 'For a skill it is also the check against `writing-for-baseline-delta.md` next to this file'
part "$PLUGIN/agents/retro.md" '^Before you write a change, '
each "retro, the edit ladder" "$T/part.md" <<'EOF'
Before you write a change, read `${CLAUDE_PLUGIN_ROOT}/references/guidance-levels.md` and go down its edit ladder for that change.
The ladder shapes a change and never widens what you may use or do: the evidence and the files listed above, three changes at most, and a fix below the text only as "The check" says.
When the ladder's first step fits a rule change and "The check" allows no check for it, go on to the ladder's second step with that rule change.
A rule change that the second step refuses is ruled out.
A change the ladder rules out is no change: say so in the report, with the evidence.
EOF
part "$PLUGIN/agents/retro.md" '^Report: '
holds "retro, the report" "$T/part.md" 'Then each rule change the ladder ruled out, with its quoted evidence, or "no rule change ruled out".'
part "$PLUGIN/skills/retro/SKILL.md" '^3\. Pass on its report'
holds "retro skill, the report" "$T/part.md" 'Then each rule change the ladder ruled out, with its quoted evidence, or that the ladder ruled out none.'
part "$BUILDER" '^Guidance text\. '
each "builder, guidance text" "$T/part.md" <<'EOF'
For a step that adds or changes a line that tells an agent what to do, in a rule file, a repo's `AGENTS.md`, an agent file, a skill or a reference an agent reads, read `${CLAUDE_PLUGIN_ROOT}/references/guidance-levels.md` first, and for such a step only.
The plan decides what the text says and where it goes.
The ladder's third and fifth step shape how you write it: change the line that already covers the idea, and write one positive rule.
EOF
row "pstack's names" "$PLUGIN/references/pstack-names.md" '`create-skill`' '| `guidance-levels.md` next to this file for the level a line belongs on and for how it is edited, then `writing-for-baseline-delta.md` next to this file, then `claude plugin validate` and the catalogue check. | The same. |'

# ── the records ──
sed -n '/^## Byte copies of gstack /,/^## Ideas only/p' "$PLUGIN/references/NOTICE.md" > "$T/notice.md"
each "records, the notice" "$T/notice.md" <<'EOF'
**garrytan/gstack** (https://github.com/garrytan/gstack) at commit `aedf1bd580711cb44749fab1b477ae25319d0e73`. MIT, Copyright (c) 2026 Garry Tan. The licence text is `gstack/LICENSE` in this folder.
This is the commit the take was read at.
Upstream changed three of the ten files of the take of 2026-12-27 after it (`review/checklist.md`, `review/specialists/cross-cutting.md` and `review/specialists/security.md`) and both files of that take's two pinned ranges.
`1c8954f6b92afb38152d7b68f0cbca206bda1092` of 2026-12-23, 68 commits later, still holds all ten, and the commits after it delete most of them by 2026-12-25.
The later versions were not read for that take.
For the take of 2026-12-28, upstream was compared at `02281892935757bbb16d7a8b1ab6a279b01f538d` of that day, 152 commits after the pin: `qa/sections/system-functional.md` is deleted there, and the four other new ranges and the licence file of skill-diet stand unchanged, the ranges at the same line numbers. No later version was taken.
- `review/checklist.md` and eight texts under `review/specialists/` (`testing`, `security`, `reliability`, `targeted`, `api-contract`, `data-migration`, `performance`, `cross-cutting`), as byte copies under `references/gstack/`.
- Lines 22 to 67 of `ship/sections/review-army.md` and lines 516 to 518 of `review/sections/full-workflow.md`, unchanged between marker lines in `references/gstack-names.md`.
- Kitsune's own text, not upstream's: the rest of `references/gstack-names.md`
- Ideas only, no text, from lines 94 to 152 of `review/sections/review-army.md`
- gstack's own notice credits tstack (https://github.com/t3dotgg/tstack, MIT, Copyright Theo Browne)
- Taken on 2026-12-28, five ranges, each unchanged between marker lines in one file of Kitsune's and pinned by sha256 in the same manifest: lines 224 to 230 of `references/preamble-full.md` and lines 168 to 173 of `ETHOS.md` in `claude/rules/evidence.md`, lines 25 to 45 of `qa/sections/system-functional.md` in `references/contract-map.md`, lines 80 to 87 of `test-audit/SKILL.md` in `references/writing-good-tests.md`, and lines 71 to 95 of `write-skill/SKILL.md` in `references/guidance-levels.md`.
- gstack's own notice says that the levels table and the edit ladder, the range from `write-skill/SKILL.md`, are adapted from skill-diet (https://github.com/nicobailon/skill-diet, MIT, Copyright (c) 2026 Nico Bailon) at `5f41df1`. Its licence text is the byte copy `gstack/licenses/MIT-skill-diet.txt` in this folder.
- Kitsune's own text of the take of 2026-12-28, not upstream's: everything outside the marker lines in the four files that got a block, and the sentences in `agents/verifier.md`, `agents/builder.md` and `agents/retro.md` that send an agent to them.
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
- Lines 175 to 180 of `ETHOS.md`: the last sentence starts inside line 178 and points at `review/gate-integrity.md`, which is not copied.
- Lines 275 to 283 of `references/preamble-full.md`, the reuse ladder: `claude/rules/simplicity.md` holds its four rungs as rungs 2 to 5
- Lines 1 to 23 of `model-overlays/fable-5.md` and lines 1 to 11 of `model-overlays/claude.md`: written for one model family, while the agents run on four.
- Lines 261 to 318 of `plan-eng-review/sections/review-sections.md`: lines 270 to 315 are the block pinned from `ship/sections/review-army.md`, but for a backslash in three lines. Lines 263 to 268 let a bounded bug ship.
- `qa/templates/functional-report-template.md`: the verifier has its own report form.
- Lines 89 to 94 of `test-audit/SKILL.md`: lines 89 to 92 are the card format of gstack's program
- Lines 58 to 79 and 95 to 232 of `test-audit/SKILL.md`, the audit: a sweep of a whole repository for tests that already exist. It runs gstack's programs and retires a test only in a batch the user approved, so in a run that asks nobody it only reports. The take list of this comparison gave it a weekly run as its carrier, and Kitsune has not built one.
- Lines 12 to 38 of `write-skill/references/diet.md`: lines 26 to 31 need gstack's eval programs
- Lines 87 to 95 of `complexity-killer/SKILL.md` and lines 3 and 22 to 24 of `docs/cut-skills.md`: the first lay out the output of the program `gstack-complexity-killer`.
- Every program and helper of gstack's, and its reviewer on a second model.
The removal rule, counted per reader: after three pipeline runs in which that reader ran, it is unwired when no fix round closed a finding of its own.
Then its row leaves the table in `skills/pipeline/SKILL.md`, its `blob` line leaves the manifest, its copy is deleted, and steps 3 and 6 of the re-sync below follow.
A reader the cap left out of a run has not run in it.
After three runs in which any reader ran, every reader is unwired and the copies of their texts go when the readers together reported nothing that a fix round closed and that no other agent of the first pass had.
What stays when a reader's copy goes: the manifest and `gstack/LICENSE` while one pinned range stands in a host file, and `gstack/licenses/MIT-skill-diet.txt` while the range from `write-skill/SKILL.md` does.
1. Review the new upstream commit and fetch it into a local clone. Run nothing from the clone.
2. Write `references/gstack/manifest.txt` anew: the `source gstack` line, the commit, the blob ids from `git ls-tree` and the sha256 of every range.
3. Bring every place that repeats the pin in step with the new manifest: in this section the commit, the sentences about later upstream versions, the bullet with the two line ranges and the bullet with the five, the four host files that second bullet names, the credit line for gstack in `README.md`, and every line of `claude/plugins/kitsune/tests/vendor-gstack.test.sh` that quotes a line of the manifest, a line of this section, a marker line of a host file or that credit line. When a file joined or left the manifest, read every file that `git grep -l gstack` lists outside `references/gstack/`, and bring in step each sentence, table row and check that counts the files or speaks of that file, by its name or in other words.
4. Run `bash claude/plugins/kitsune/scripts/vendor-pstack.sh copy <clone> claude/plugins/kitsune/references/gstack`.
5. Cut every range anew with `git show` and `sed -n` into the file that holds its block: `references/gstack-names.md`, `references/contract-map.md`, `references/writing-good-tests.md`, `references/guidance-levels.md` or `claude/rules/evidence.md`. Bring the marker lines in step with the manifest, and read the copied texts again for sentences that Kitsune's own text in those files must name.
6. Run `bash claude/plugins/kitsune/scripts/vendor-pstack.sh check claude/plugins/kitsune/references/gstack claude/plugins/kitsune/references/gstack-names.md claude/plugins/kitsune/references/contract-map.md claude/plugins/kitsune/references/writing-good-tests.md claude/plugins/kitsune/references/guidance-levels.md claude/rules/evidence.md` and `bash claude/plugins/kitsune/tests/vendor-gstack.test.sh`. A red check names what is not in step yet.
EOF
check "records: the notice's line on ideas from gstack points at the section" yes \
  "$(grep '^- \*\*garrytan/gstack\*\* (MIT)' "$PLUGIN/references/NOTICE.md" | grep -qF 'Its byte copies, taken on 2026-12-27 and 2026-12-28, have their own section above.' && echo yes)"
while IFS='%' read -r file words; do holds "records, $file" "$REPO/$file" "$words"; done <<'EOF'
README.md%one full pass by two reviewers, the verifier and up to five readers of gstack's review texts at the same time
README.md%`reviewer` (four parts, named by its brief:
README.md%the fix part checks what one fix round changed, the reader part reads the change against one of gstack's review texts,
README.md%`builder` (implements the plan with the inner test loop, answers gstack's value bar before it writes a new test, reads the levels and the edit ladder before it writes guidance text
README.md%proves with a run the one fact a change is safe because of, goes through gstack's contract map for a changed surface without a UI and lists the outcomes under `Contracts:`
README.md%pull requests for at most three changes tied to evidence and put through the edit ladder
README.md%`references/gstack/` holds gstack's review checklist, eight of its specialist texts and its licence as byte copies, and `references/gstack-names.md` says how they read here.
README.md%`references/contract-map.md`, `references/guidance-levels.md` and the first section of `references/writing-good-tests.md` each hold one pinned range of gstack's between marker lines, `claude/rules/evidence.md` holds two, as `references/gstack-names.md` does, and `references/gstack/licenses/` holds the licence of skill-diet, which one of them is adapted from.
README.md%The same script checks the copies and the ranges when it is given that folder and those five files.
README.md%`principles.md` (pstack's index of its 24 principles), `evidence.md` (gstack's passages on evidence for a claim and on gates),
README.md%- `references/gstack/` and seven marked blocks in five files (`references/gstack-names.md`, `references/contract-map.md`, `references/writing-good-tests.md`, `references/guidance-levels.md` and `claude/rules/evidence.md`): gstack from [garrytan/gstack](https://github.com/garrytan/gstack) (MIT, Copyright (c) 2026 Garry Tan, pinned `aedf1bd`), verbatim. gstack adapted the levels and the edit ladder in `references/guidance-levels.md` from [nicobailon/skill-diet](https://github.com/nicobailon/skill-diet) (MIT, Copyright (c) 2026 Nico Bailon).
AGENTS.md%bash claude/plugins/kitsune/tests/vendor-gstack.test.sh # the vendoring script on a second source and with several host files, the check on the repo's copies of gstack's texts, and the text that wires the readers into the reviewer and the pipeline and the passages into the rule file, the verifier, the builder and the retro
AGENTS.md%gstack's pinned ranges stand between marker lines in five host files, which the notice (`references/NOTICE.md`) names, and `check` gets all five after the folder.
AGENTS.md%The same holds for gstack's review texts and `references/gstack/manifest.txt`, with `references/gstack` as the last argument of `copy`.
test.sh%run bash $P/tests/vendor-gstack.test.sh
EOF
row "records" "$PLUGIN/references/model-routing.md" "Review, a reader of the first pass" '| `opus` | high |' "the reviewer file's own model and effort. A reader is one more full read of the change |"

echo "vendor-gstack: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
