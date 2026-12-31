#!/bin/bash
# Tests the pipeline's own send-back: scripts/pr-open-findings.sh against a stub gh, and
# the sentences that carry the rest in the pipeline skill, the shipper's file and the docs.
# The filter that says who wrote a PR text is taken from the skill and run with jq.
# The stub logs every call, prints the text file for `pr view` byte for byte and keeps what
# `pr edit` was given. As the real gh does, it prints the PR's URL on stdout after an edit.
#   bash claude/plugins/kitsune/tests/own-send-back.test.sh
PLUGIN="$(cd "$(dirname "$0")/.." && pwd)"
ROOT="$(cd "$PLUGIN/../../.." && pwd)"
SCRIPT="$PLUGIN/scripts/pr-open-findings.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-own-send-back.XXXXXX")
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/tmp"
cat > "$T/bin/gh" <<STUB
#!/bin/sh
echo "\$*" >> "$T/calls"
case "\$1 \$2" in
  "pr view") [ -f "$T/fail-view" ] && { echo 'gh: no such PR' >&2; exit 1; }; cat "$T/text" ;;
  "pr edit")
    [ -f "$T/fail-edit" ] && { echo 'gh: edit refused' >&2; exit 1; }
    while [ \$# -gt 0 ]; do [ "\$1" = --body-file ] && cp "\$2" "$T/edited"; shift; done
    echo 'https://github.com/o/r/pull/7' ;;
  *) echo "gh: unknown call \$*" >&2; exit 1 ;;
esac
STUB
chmod +x "$T/bin/gh"
PASS=0; FAIL=0
check() {  # check <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}

# ── the section script ──
reset() { rm -f "$T/calls" "$T/edited" "$T"/fail-*; printf -- '- Nit, a.sh, line 3: x\n' > "$T/section"; }
rewrite() { PATH="$T/bin:$PATH" TMPDIR="$T/tmp" bash "$SCRIPT" "$@" >"$T/out" 2>"$T/err"; rc=$?; }
again() { cp "$T/edited" "$T/text"; rm -f "$T/calls" "$T/edited"; printf "$1" > "$T/section"; rewrite 7 "$T/section"; }  # again <section text>: the next rewrite reads what the last one wrote
becomes() { check "$1" same "$(cmp "$T/want" "$T/edited" 2>&1 && echo same)"; }  # becomes <label>: the edit is $T/want, byte for byte
edits() { grep -c '^pr edit' "$T/calls" 2>/dev/null; }
START='<!-- open-findings:start -->'; END='<!-- open-findings:end -->'
NEW="$START\n## Open findings\n\n- Nit, a.sh, line 3: x\n\n$END\n"  # the block the script writes from the section file of reset
NONE="$START\n## Open findings\n\nNone.\n\n$END\n"

reset; printf "Intro\n\n$START\n## Open findings\n\nold\nold 2\n\n$END\n\n## What\n\nbody\n" > "$T/text"
printf "Intro\n\n$NEW\n## What\n\nbody\n" > "$T/want"
rewrite 7 "$T/section"
check "R62 replaced: exit 0" 0 "$rc"; becomes "R62 the block between the marker lines is replaced"
check "R62 the read is of the PR of the call, as GitHub stores its text" 'pr view 7 --json body --template {{.body}}' "$(grep '^pr view' "$T/calls")"
check "R62 the edit goes to the PR of the call, from the file in the script's own folder" "pr edit 7 --body-file $T/tmp/pr-open-findings.*/new" "$(grep '^pr edit' "$T/calls" | sed 's/\(pr-open-findings\)\.[A-Za-z0-9]*/\1.*/')"
check "R71 the whole stdout when replaced" "pr-open-findings: PR 7, section replaced" "$(cat "$T/out")"
check "R62 no temp folder is left" "" "$(ls -A "$T/tmp")"

reset; printf "$START\n$END\nbody" > "$T/text"; printf -- '- one' > "$T/section"
printf "$START\n## Open findings\n\n- one\n\n$END\nbody" > "$T/want"
rewrite 7 "$T/section"; becomes "R62 an empty block on the first line, a file and a text without a last line break"

for tail in "old\n$END\n" "old\n$END" "$END"; do
  reset; printf "Intro\n$START\n## Open findings\n$tail" > "$T/text"; printf "Intro\n$NEW" > "$T/want"
  rewrite 7 "$T/section"; becomes "R63 a block at the end of the text is replaced whole: '$tail'"
done

reset; printf "Intro\n### Open findings\n## Open findings here\n $START\n$END x\nbody" > "$T/text"
printf "$NEW\nIntro\n### Open findings\n## Open findings here\n $START\n$END x\nbody" > "$T/want"
rewrite 7 "$T/section"; check "R64 added: exit 0" 0 "$rc"; becomes "R64 a text without a marker line and without the heading gets the block above its first line"
check "R71 the whole stdout when added" "pr-open-findings: PR 7, section added" "$(cat "$T/out")"
reset; : > "$T/text"; printf "$NEW\n" > "$T/want"
rewrite 7 "$T/section"; becomes "R64 an empty text"

# Add, then replace. $rest is the text that is not the pipeline's: every byte of it stays.
for rest in 'One sentence.\nA second one.\n\n## What\n\nbody\n' 'Fixes the retry loop.\nDeploy note: restart the worker.\n'; do
  reset; printf "$rest" > "$T/text"; rewrite 7 "$T/section"
  printf "$NEW\n$rest" > "$T/want"; becomes "R64 added above a text that starts with a paragraph: '$rest'"
  again 'None.\n'; printf "$NONE\n$rest" > "$T/want"; becomes "R62 and then replaced, with the paragraph kept: '$rest'"
done
reset; printf '## What\n\nbody\n' > "$T/text"; printf -- '- Nit\n# comment\n## Heading\nmore\n' > "$T/section"
rewrite 7 "$T/section"; again 'None.\n'; printf "$NONE\n## What\n\nbody\n" > "$T/want"
becomes "R62 a section that held a line with a # leaves nothing of itself"

reset; printf "## Open findings\n\nabove\n\n$START\n## Open findings\n\nold\n\n$END\n\n## Open findings\n\nquoted\n" > "$T/text"
printf "## Open findings\n\nabove\n\n$NEW\n## Open findings\n\nquoted\n" > "$T/want"
rewrite 7 "$T/section"; becomes "R65 a heading of the same words outside the block stays, above it and below it"

reset; printf "Intro \t\303\274\r\n\r\n$START\r\n## Open findings\r\n\r\nold\r\n$END\r\n\r\n## What\r\n\\\\n body\r\nlast" > "$T/text"
printf "Intro \t\303\274\r\n\r\n$NEW\r\n## What\r\n\\\\n body\r\nlast" > "$T/want"
rewrite 7 "$T/section"; becomes "R66 CR LF: the block is found and every other line keeps its bytes"
check "R66 CR LF: the block was there" "pr-open-findings: PR 7, section replaced" "$(cat "$T/out")"

refused() {  # refused <label> <text>
  reset; printf "$2" > "$T/text"; rewrite 7 "$T/section"
  check "R96 $1: exit 1, no edit, no line on stdout" "1 0 " "$rc $(edits) $(cat "$T/out")"
  check "R96 $1: the reason" "pr-open-findings: the text of PR 7 has a section without a clean pair of marker lines, nothing changed" "$(cat "$T/err")"
}
refused "a heading in a code fence and no marker lines" 'Intro\n```\n## Open findings\n\nquoted\n```\n\n## What\n'
refused "a heading with CR LF and no marker lines" 'Intro\r\n## Open findings\r\nold\r\n'
refused "a start marker without an end marker" "$START\n## Open findings\n\nold\n"
refused "an end marker without a start marker" "Intro\n$END\nbody\n"
refused "two start markers" "$START\n$START\nold\n$END\n"
refused "two end markers" "$START\nold\n$END\n$END\n"
refused "the end marker before the start marker" "$END\nold\n$START\n"

reset; printf "Intro\n\n$NEW\n## What\n" > "$T/text"
rewrite 7 "$T/section"; check "R67 equal: exit 0, no edit" "0 0" "$rc $(edits)"
check "R71 the whole stdout when unchanged" "pr-open-findings: PR 7, section unchanged" "$(cat "$T/out")"

reset; printf 'Intro\n' > "$T/text"; touch "$T/fail-view"
rewrite 7 "$T/section"; check "R68 the text cannot be read: exit 1, no edit, no line on stdout" "1 0 " "$rc $(edits) $(cat "$T/out")"
check "R68 gh's message, then the reason" "$(printf 'gh: no such PR\npr-open-findings: could not read the text of PR 7')" "$(cat "$T/err")"
for tool in awk head tail; do  # a cut text is never sent
  reset; printf "Intro\n$NEW\nbody\n" > "$T/text"; printf 'None.\n' > "$T/section"
  printf '#!/bin/sh\nexit 1\n' > "$T/bin/$tool"; chmod +x "$T/bin/$tool"; rewrite 7 "$T/section"; rm "$T/bin/$tool"
  check "R68 $tool fails between the read and the edit: exit 1, no edit" "1 0" "$rc $(edits)"
done
# The script reads the section file as `cat < file`, so with no argument. Every other cat still works.
reset; printf "Intro\n$NEW\nbody\n" > "$T/text"
printf '#!/bin/sh\n[ $# -eq 0 ] && exit 1\nexec %s "$@"\n' "$(command -v cat)" > "$T/bin/cat"; chmod +x "$T/bin/cat"
rewrite 7 "$T/section"; rm "$T/bin/cat"
check "R68 the section file cannot be read for the block: exit 1, no edit" "1 0" "$rc $(edits)"
reset; printf 'Intro\n' > "$T/text"; touch "$T/fail-edit"
rewrite 7 "$T/section"; check "R69 the edit fails: exit 1, no line on stdout" "1 " "$rc $(cat "$T/out")"
check "R69 gh's message, then the reason" "$(printf 'gh: edit refused\npr-open-findings: could not write the text of PR 7')" "$(cat "$T/err")"

wrong() {  # wrong <label> <argument>...
  local label=$1; shift; reset; : > "$T/empty"; rewrite "$@"
  check "R70 $label: exit 2, no call of gh" "2 no" "$rc $([ -e "$T/calls" ] && echo called || echo no)"
  check "R70 $label: the usage line" "usage: pr-open-findings.sh <pr number> <section file>" "$(cat "$T/err")"
}
wrong "no argument"
wrong "one argument" 7
wrong "three arguments" 7 "$T/section" more
wrong "an empty number" '' "$T/section"
wrong "a number with a letter" 7a "$T/section"
wrong "an option as the number" -7 "$T/section"
wrong "a file that is missing" 7 "$T/none"
wrong "an empty file" 7 "$T/empty"
wrong "a folder" 7 "$T/bin"
printf 'x\n' > "$T/locked"; chmod 000 "$T/locked"
wrong "a file that cannot be read" 7 "$T/locked"
for marker in "$START" "$END"; do
  printf 'x\n%s\ny\n' "$marker" > "$T/marked"; wrong "R113 a file with the line $marker" 7 "$T/marked"
  printf 'x\n%s\r\ny\n' "$marker" > "$T/marked"; wrong "R113 a file with the line $marker and a CR" 7 "$T/marked"
done
printf 'x\n%s\n' "$END" > "$T/-v"
cd "$T"; wrong "R113 a file named -v with a marker line" 7 -v </dev/null; cd "$OLDPWD"
reset; printf 'Intro\n' > "$T/text"; printf -- '- Nit, a.sh, line 3: the line `%s` is quoted\n' "$END" > "$T/section"
rewrite 7 "$T/section"; check "R113 a line that only quotes a marker is accepted: exit 0, one edit" "0 1" "$rc $(edits)"

# ── the texts. A check looks for words on one line of the named part, so a sentence that is gone or changed fails ──
holds() { check "$1: $3" yes "$(grep -qF -e "$3" "$2" 2>/dev/null && echo yes)"; }  # holds <label> <file> <words>
each() {  # each <label> <text>: one check per line of stdin, <requirements> <words>. The text is kept, since a pipe reads once
  cat "$2" > "$T/part"
  while IFS= read -r words; do holds "${words%% *} $1" "$T/part" "${words#* }"; done
}

each "test.sh" "$ROOT/test.sh" <<'EOF'
R94 run bash $P/tests/own-send-back.test.sh
EOF
each "AGENTS.md" <(sed -n '/^## Commands$/,/^## Architecture$/p' "$ROOT/AGENTS.md") <<'EOF'
R94 bash claude/plugins/kitsune/tests/own-send-back.test.sh #
EOF

# In these two files one paragraph is one line, so a check reads the paragraph that opens with the given words.
SHIPPER="$PLUGIN/agents/shipper.md"
opens() { awk -v words="$2" 'index($0, words) == 1' "$1"; }  # opens <file> <words>
each "shipper, send-back mode" <(opens "$SHIPPER" "Send-back mode, when your brief says so") <<'EOF'
R28 Make one more commit, `fix(<scope>): <the comments' gist>`. Push it with the same `git push -u origin <branch>`. Then reply with `gh pr comment <n> --body-file <file>`, not a new PR
R28 and the last line `<!-- kitsune -->`.
R161 The reply also holds each answer to a comment that your brief gives.
R119 Write that file outside the repo, in the session scratchpad or the temp folder, never in the working tree.
R29 With the line `No round changed a file` in your brief, make no commit and push nothing, say in the reply that no file was changed, and write the rest of the reply as it stands.
R112 Your brief then holds no verify report, and the "Not verified" list says that no check ran in this send-back, because no round changed a file.
R103 When `git status --porcelain` prints anything in that case, stop and report it, and commit nothing.
EOF
each "shipper, own send-back" <(opens "$SHIPPER" 'Own send-back, when your brief has the line `This is the own send-back`') <<'EOF'
R28 Send-back mode holds, with these differences.
R31 The commit subject is `fix(<scope>): <what the fix changed, in a few words>`, as in `fix(pipeline): the reply names what stopped the run`, and never a list of finding numbers.
R32,R33 The reply's first line says that the pipeline started this send-back by itself for the findings the PR named as open.
R32 When the brief holds no comment of Max's, that line also says that Max asked for none of it.
R33 When the brief holds comments of his, that line says how many of them this send-back took up, in place of the words that he asked for none of it.
R17,R33 A comment that asks for no change is answered in the reply and counts among them.
R18 A finding the brief marks as settled by a comment of Max's is named in the reply with that comment, and never under `Open findings`.
R38 No sentence of the reply asks Max whether the pipeline should fix a finding.
EOF
each "shipper, open findings" <(opens "$SHIPPER" "Open findings, in both modes.") <<'EOF'
R41,R42 In a first run the PR body then starts with a section `## Open findings`, above the template's first section: one line per finding with `Blocking` or `Nit`, its file, its line and what is wrong, as the brief gives them, and one last sentence.
R101 or a send-back whose PR text still names a finding as open.
R41 With the line `Own send-back follows: yes` in the brief, that sentence says that the pipeline starts one send-back by itself for the findings above that wait on no decision of Max's, and that this section then says what is still open.
R42,R43 With the line `Own send-back follows: no`, and with a brief that has neither line, it says that a comment on the PR starts the next fix.
R97 That section starts with the line `<!-- open-findings:start -->` right above its heading and ends with an empty line and the line `<!-- open-findings:end -->`, each alone on its line and exactly as written here, because the pipeline finds the section by them.
R35,R44 A finding the brief marks as a decision finding is written as an action item after the words of its line, in the section of a first run and in the reply of an own send-back: the call, the pipeline's pick, what it changes for Max, the evidence and the risk, as the brief gives them.
R101 A finding the brief gives as an action item is written as the brief gives it, in every reply.
R34 In send-back mode the reply starts with the same section without its two marker lines, and in an own send-back the section comes right after the reply's first line.
R36 In a reply the section's last sentence is always that a comment on the PR starts the next fix.
R2 A brief that lists none gets no such section and no sentence about open findings anywhere in the body.
R37,R144,R162,R173 The same holds for a reply, with three exceptions: the first line of an own send-back still names the findings the PR named as open, what the brief says on a PR text that was not read, on carried findings that are not known, on the next comment or on what a comment asked for and was not done, stands in the reply as given, and so does each answer to a comment that the brief gives.
R45 The section that the pipeline rewrites at the top of the PR text after a send-back is none of your work.
EOF

PIPELINE="$PLUGIN/skills/pipeline/SKILL.md"
between() { awk -v from="$2" -v to="$3" 'index($0, from) == 1 { on = 1 } on && index($0, to) == 1 { exit } on' "$1"; }  # between <file> <first words of the first line> <first words of the line after the last>
each "pipeline, the description" <(opens "$PIPELINE" "  Use when an approved spec and plan exist") <<'EOF'
R87 and ends in a published PR or a report. A first run that ships with findings named as open then starts one send-back by itself for those that wait on no decision of Max's.
EOF
check "R88 the catalogue row holds the description" yes "$(opens "$PLUGIN/references/catalogue.md" '| `kitsune:pipeline` ' | grep -qF -e "$(opens "$PIPELINE" "  Use when an approved spec and plan exist" | sed 's/^  //')" && echo yes)"
each "pipeline, the run state" <(opens "$PIPELINE" "5. Write the run state") <<'EOF'
R72 one JSON object `{"feature", "stage", "started", "fixRounds", "blockers", "pr", "prNumber", "stages", "briefThrough", "ownSendBack"}`
R20 `briefThrough` the newest comment time a send-back brief read. A first run that goes on to an own send-back sets it to the time the PR was created.
R72,R73 `ownSendBack` is `true` in the state of an own send-back and absent in every other. It stays in the file after that send-back ended, until a comment send-back or a new first run writes the file.
EOF
each "pipeline, the ship" <(opens "$PIPELINE" "5. **Ship**") <<'EOF'
R40,R44 In a first run with open findings the brief also has the line `Own send-back follows: yes` or `Own send-back follows: no`, as the section on the own send-back decides it, and it marks each decision finding and gives the parts that section names for it.
EOF
each "pipeline, Checked" <(opens "$PIPELINE" 'The words after `security review`') <<'EOF'
R120 A fix round is checked when both agents of its fix check reported with their contract lines, whatever `COMMANDS:` said.
R120 One `Fix check` line for each checked round.
R120,R122 Each other fix round has a line in its place: `- Fix round <n>: not checked, it changed no file.` when it got no fix check because its two snapshot ids are equal, else `- Fix round <n>: not checked, no complete fix check.`
R120 A run without a fix round has neither line.
R123 The `Checked` section of a send-back also has no `Reviewed once` line, and the words on what the send-back checked stand in its place.
R124 The first pass of a first run is complete when the code part, the spec part and the verifier each reported with their contract lines, whether or not every reader did.
R124 A first run whose first pass is complete keeps the `Reviewed once` line, also when it stopped later.
R126 A first run whose first pass is not complete, also one that ended before its first pass began, has no `Reviewed once` line, and its section says in that place that the first pass was not complete.
R39 When a send-back ran a fix round and checked each one, it says that this run checked its own fix rounds and nothing else.
R121 When it checked some of its fix rounds and not others, it says that the only fix rounds this run checked are those with a `Fix check` line.
R125 When it checked no fix round, also when none ran, it says that this run checked no fix round.
R127 An own send-back that ended before item 6 of "The own send-back" wrote its state has no `Checked` section of its own, and the final report then carries the first run's section alone.
R39 The `Checked` section of an own send-back also says that the pipeline started this send-back by itself.
R111 When no round of an own send-back changed a file, also when no round ran, and whether or not a shipper started, the section says that no round changed a file and that nothing was checked.
R111 Those words stand in place of any other words on what the send-back checked, and the section then has no `Fix check` line and no `not checked` line.
EOF
each "pipeline, the Checked template" <(between "$PIPELINE" "## Checked" 'The words after `security review`') <<'EOF'
R124 - Reviewed once: every line that no fix round changed. No second full review ran.
EOF
each "pipeline, a send-back's state" <(opens "$PIPELINE" "The PR is the conversation") <<'EOF'
R74 A comment send-back, which a comment of Max's or a request by hand starts, writes the file without `ownSendBack` and removes one that is there.
EOF
each "pipeline, a send-back's fix round" <(opens "$PIPELINE" "2. **Fix round** as in stage 3") <<'EOF'
R145 with those of the comments that are items as the whole brief.
R98,R131 Before its first fix round a comment send-back checks who wrote the PR text, and it reads the section at the top of that text only when the check passes.
R131 The check is one command, with the values step 1 uses: `gh api graphql --hostname <host> -f query='query { repository(owner: "<owner>", name: "<repo>") { pullRequest(number: <n>) { author { login } userContentEdits(first: 100) { totalCount nodes { editor { login } } } } } }' --jq '.data.repository.pullRequest | (.author.login == "<login>") and (.userContentEdits.totalCount == (.userContentEdits.nodes | length)) and ([.userContentEdits.nodes[] | .editor.login] | all(. == "<login>"))'`.
R150 A call that exits with another code than 0 is run once more, and the answer of that second call counts.
R151,R152 A call that exits 0 is not run again, whatever it prints, and neither is a call that a permission gate denies.
R131 It passes only when the command exits 0 and prints the one line `true`: the PR was opened under Max's login, every edit of its text is under that login, and every edit was read.
R98 Then read the section: `gh pr view <n> --json body --jq .body`, the lines between `<!-- open-findings:start -->` and `<!-- open-findings:end -->`.
R163,R164 This read is run once more, as the check is, only after an exit code other than 0 that no permission gate caused, and the answer of that second call counts.
R98 The findings those lines name are the carried findings.
R98 The sentences of the section that name no finding (on a comment, on the own send-back, the counts) are none.
R98 A text with no marker line and no line `## Open findings` has no section and so no carried finding.
R182 A section without a clean pair of marker lines gives no carried finding either: the findings under the heading `## Open findings` then count as text the run did not read, and every other part of the text stays read.
R99 A carried finding is no item of the brief unless a comment of the brief asks for its fix.
R145,R174 In a comment send-back each comment that asks for a change is an item, also one that only points at the change, wherever what it points at is written.
R145 Two parts of an ask are left out.
R175 One is what the run could take only from PR text that it did not read: it does not read the PR text after a check that did not pass or a read of the text that failed, and of a section without a clean pair of marker lines it knows no finding.
R141,R177 So an ask for the fix of the open findings, or of one of them, takes in the carried findings and what an earlier reply, `docs/specs/<feature>/rulings.md` or the comment's own words name of them, and nothing else.
R176 The other is what a comment points at and the run finds nowhere.
R178 What is left out is not done: the shipper's brief says so for the reply, and the report says it too.
R181 A comment of whose ask nothing is left is no item.
R169 A comment that asks for no change, as one does that only asks for a reason or only speaks against a finding, is no item.
R148 The reply answers each comment that is no item, and the shipper's brief gives that answer.
R146 With no item left, no fix round runs: the run goes to its ship with the line `No round changed a file` in the shipper's brief.
R159 In the run state of a comment send-back with no fix round, `fix`, `review` and `verify` stay in `stages` with `todo`, `ship` gets `running` and then `done` as in any run, and `fixRounds` stays 0.
R147 A comment send-back with no fix round runs the check all the same, and reads the section when the check passes.
R137 When the check did not pass, the run has no carried finding and no agent of the run reads the section.
R137 Every brief of the run then says that no section `Open findings` was read and that no agent reads one.
R143 An own send-back reads no section, so it runs no such check.
EOF

each "pipeline, a send-back's brief" <(opens "$PIPELINE" "1. **The brief.**") <<'EOF'
R158 When no fix round runs, write it before the ship.
R184 Then read only the text under that login, compared exactly and filtered with `--jq` before it reaches you, so nobody else's comment is ever read
EOF

# The filter of that command, as the skill has it, on answers of the shape GitHub gives. The logins are made up.
FILTER=$(opens "$PIPELINE" "2. **Fix round** as in stage 3" | sed -n "s/.*gh api graphql .* --jq '\([^']*\)'.*/\1/p" | sed 's/<login>/me/g')
wrote() {  # wrote <label> <want> <author> <count of edits> <the edits read>
  check "$1" "$2" "$(printf '{"data":{"repository":{"pullRequest":{"author":%s,"userContentEdits":{"totalCount":%s,"nodes":%s}}}}}' "$3" "$4" "$5" | jq "${FILTER:-empty}" 2>&1)"
}
ME='{"login":"me"}'; MINE='{"editor":{"login":"me"}}'; OTHERS='{"editor":{"login":"other"}}'
HUNDRED="[$MINE$(printf ",$MINE%.0s" $(seq 99))]"
wrote "R132 opened under the login, never edited" true "$ME" 0 '[]'
wrote "R132 every edit under the login" true "$ME" 2 "[$MINE,$MINE]"
wrote "R132 100 edits, all read" true "$ME" 100 "$HUNDRED"
wrote "R133 one edit under another login, the newest under the login again" false "$ME" 3 "[$MINE,$OTHERS,$MINE]"
wrote "R133 an edit under a login that differs only in case" false "$ME" 1 '[{"editor":{"login":"Me"}}]'
wrote "R134 opened under another login, never edited" false '{"login":"other"}' 0 '[]'
wrote "R134 opened under another login, every edit under the login" false '{"login":"other"}' 1 "[$MINE]"
wrote "R134 opened under an account GitHub no longer names" false null 0 '[]'
wrote "R135 101 edits, 100 read" false "$ME" 101 "$HUNDRED"
wrote "R136 an edit without an editor" false "$ME" 2 "[$MINE,{\"editor\":null}]"

each "pipeline, a send-back's ship" <(opens "$PIPELINE" '4. **Ship**: `kitsune:shipper` in send-back mode') <<'EOF'
R149 When step 2 left a comment send-back no item, the shipper only replies, with no commit and no push, and its brief says that no check ran, in place of the verify reports.
R45 After every send-back that ships, once the shipper has reported, rewrite the section `Open findings` at the top of the PR text: write its text with the Write tool to a file in the session scratchpad and run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/pr-open-findings.sh <PR number> <file>`.
R62 The script writes that text under the heading `## Open findings` between the two marker lines, and replaces that block and nothing else.
R46 The text is `None.` when nothing is open.
R47 Otherwise it is one line per open finding, as the reply names them, and the sentence that a comment on the PR starts the next fix.
R49 After a comment send-back it has no sentence on an own send-back.
R49 The sentence with the counts is such a sentence and goes too.
R50,R138 A PR text without the section gets one, also when it then holds `None.`, unless the rewrite is left out.
R100 In a comment send-back a carried finding is still open at the ship, with two exceptions: one that a comment asked to fix and the fix check closed, and one that a comment of Max's settled.
R100 A comment settles a finding when it speaks against it, as item 7 of the own send-back's section says.
R101 The open findings in the shipper's brief and in the rewritten section are then the carried findings still open, as the section named them, and what this send-back's own checks left open.
R114 They are in the brief also when the table ships with nothing open, so the reply and the section name the same findings.
R101 A finding the section gave as an action item is written as it stands.
R102 When the text could not be read, or its section has no clean pair of marker lines, the carried findings are not known: leave the rewrite out, and have the reply and the report say so.
R138 When the check of step 2 did not pass, a comment send-back leaves the rewrite out too, also when the PR text has no section.
R142 Its open findings are then what its own checks left open.
R139,R140,R142 The shipper's brief gives one sentence for the reply, and the report has it too: the run did not read the PR text for open findings and did not rewrite a section `Open findings` there, so the text may name findings the reply does not, and the reason.
R139 After exit 0 and the one line `false`, the reason is that the check did not show that the PR was opened under Max's login and that every edit of its text is under it.
R140 After anything else, a denied call included, the reason is that the read of who edited the text failed.
R166,R168,R170 In two states, and in no other, every reply and the report of a comment send-back also say that a comment on the PR starts the next fix when it names the change in its own words, with the reason.
R166 After exit 0 and the one line `false` the reason is that this run and each later one do not read the PR text.
R170 With a section that was read and has no clean pair of marker lines, the reason is that neither this run nor a later one knows which findings the section names as long as those lines are not put right.
R167,R168 After a read that failed, of who edited the text or of the text itself, they say that a new comment on the PR starts the next fix, and only where something of a comment's ask was not done, as step 2 says.
R102,R166,R167,R170 The shipper's brief gives each sentence that this step has the reply say.
R52 A script that is denied or exits with a code other than 0 undoes nothing: the push and the reply stay, and the report names the denial, or the code and what the script printed.
EOF
each "pipeline, a send-back's stop" <(opens "$PIPELINE" 'A run that stops on `COMMANDS: fail`') <<'EOF'
R179,R180 In a comment send-back that reply also holds each answer and each sentence that steps 2 and 4 have a reply give in the state of the run.
R154 A comment send-back whose shipper stops on a changed file though its brief has the line `No round changed a file` also replies on the PR through `gh pr comment` with the marker.
R154 That reply says what stopped it, that a file in the checkout is changed and that the next send-back starts only once the tree is clean.
R155 It holds each answer and each sentence that the shipper's brief gave for the reply.
R156 The run made no fix, so the reply names no uncommitted one.
R157 The run then sets `stage` to `stopped`.
EOF
each "pipeline, own send-back" <(between "$PIPELINE" "## The own send-back" "## Rules that hold the whole run") <<'EOF'
R1 A first run that ships with an open finding that is no decision finding goes on in the same turn, once the shipper has reported, with one send-back for it, and asks Max nothing.
R4,R5 No send-back starts another, neither the own one nor a comment send-back, also when it ends with findings open.
R13 Read the run state file. Only a run whose first stage entry is `build` and whose file has no `ownSendBack` may start the own send-back.
R2,R3 A run that shipped with nothing open starts none, and neither does a run that stopped with no PR.
R6 An open finding is a decision finding in three cases.
R6 Closing it needs a step that `rules/evidence.md` reserves for Max by name: deleting or skipping a test, a golden file made anew over output the finding calls wrong, a wider timeout, a suppression, a commit with `--no-verify`.
R6 Or closing it would reverse what the spec, the plan or `rulings.md` records as a decision of Max's, as a finding does that asks to hold the PR back where he decided that it opens.
R6 Or a fix round of the run recorded it as a blocker.
R7 A decision finding is no item of the own send-back.
R40 With at least one open finding that is no decision finding, the shipper's brief gets the line `Own send-back follows: yes`.
R8 When every open finding is a decision finding, the brief gets `Own send-back follows: no`, and no send-back starts.
R44 The brief marks each decision finding and gives, for each one, the call, the pipeline's pick, what it changes for Max, the evidence and the risk.
R15 write `stage` as `done`, `pr` and `prNumber`, as for any shipped run.
R10,R20 First `gh pr view <n> --json state,createdAt --jq '.state, .createdAt'`, which prints two lines, the state and the time the PR was created.
R11 A call that fails is run once more, here and at every later read of the state, and one that fails twice counts as not `OPEN`.
R10 A first line that is not `OPEN`, or a second line that is no time, ends the own send-back with nothing written to the PR.
R20 With `OPEN` and the time, write `briefThrough`, set to that time, into the run state file at once, and change nothing else in the file.
R9 Then `git status --porcelain` prints nothing.
R12 `git fetch origin`, the fast-forward and the count of the Send-back section pass, and the repo and the login of its step 1 are read.
R118 The fetch, each of these `gh` calls and each read of the comments in item 6 is run once more when it fails, before it counts as failed.
R15 A check that fails ends the own send-back before it began: `stage`, `started` and `stages` stay as the first run's ship left them, `stage` is not set to `stopped`, and item 12 follows.
R14,R17 Take the time now. Then read Max's comments as step 1 of the Send-back section says, with `briefThrough` as the cutoff.
R15,R108 A read that fails ends the own send-back before it began, as a failed check of item 5 does.
R12 The sentence there that `/kitsune:pipeline <feature>` runs the send-back once `gh` answers is not said here, because a send-back by hand takes comments only.
R14,R72 Only then write the send-back's state as the Send-back section says, with `ownSendBack` set to `true` and `started` set to the time taken before the read.
R75 Once the brief of item 7 is known, write one line in chat, in place of a send-back's first message: the PR's URL, the count of open findings, and for how many of them the own send-back runs.
R17 Each comment found that asks for a change is a `Blocking` item.
R17 A comment that asks for no change, as one does that only speaks against a finding, is no item: the reply answers it, and it counts among the comments the reply's first line names.
R21 With a comment found, raise `briefThrough` in the same write to the newest comment time.
R19,R20 No comment found does not end this run, and `briefThrough` stays as it is.
R16 Every finding open at the ship that is no decision finding is an item, with `Blocking` or `Nit`, its file, its line and the report it came from.
R18 Where a comment speaks against a finding, the comment holds: the finding is no item and is not open afterwards, and the reply names it with the comment that settled it.
R18 A comment speaks against a finding when doing what both say is not possible, as with a finding that asks for a new name and a comment that says the name stays.
R104 A decision finding whose decision a comment of Max's makes is an item through that comment, and it is not open afterwards when the fix check closed it.
R22 The items are the whole brief of the first fix round. Step 2's words on the comments as the whole brief hold for a comment send-back.
R106 With no item left, no fix round runs: the run goes to its ship with the line `No round changed a file` in the shipper's brief, and the reply and the rewrite follow.
R23 The bound is that of any run: two fix rounds and one more for nits alone, each with its fix check.
R24 Every fix round is narrow, the first one included: its brief says so in the words stage 3 has for it.
R25 Each fix check runs as step 3 of the Send-back section says, with `Send-back` as the second line of the reviewer's brief and with no reader.
R30 A fix round whose two snapshot ids are equal changed no file: it gets no fix check, no further round follows, and the run goes to its ship.
R107 When the fix check before such a round said `COMMANDS: fail`, the run stops instead, as it does on a failing command after the second fix check.
R30 A round without ids counts as one that changed a file.
R26 Read the PR's state again, with `gh pr view <n> --json state --jq .state`, right before every start of the shipper, also the start after a review-gate deny.
R26 When it is not `OPEN`, push nothing and write nothing to the PR, and set `stage` to `stopped`.
R27,R60 The report says which state the PR has or that it could not be read, and that the section of the PR still announces the own send-back.
R27 When a round changed a file, the report also says that the checked fix sits uncommitted in the checkout, that the mod's cleanup and retro wait for a clean tree, and that Max commits and pushes the fix by hand or discards it.
R28 `kitsune:shipper` in send-back mode, with the line `This is the own send-back` in its brief
R33 each comment of Max's that was read and how many there were
R18 each finding a comment settled, with that comment
R34,R35 the findings open now, with each decision finding marked and given as item 3 says
R34,R104,R110 The findings open now are the decision findings, except any that item 7 says is not open afterwards, and what the last fix check left open, or every item when no fix check ran, a comment of Max's that asks for a change included, named with what it asked for.
R34,R128 After a nit round, a `Blocking` item that the second fix check left open is open now too.
R28,R39 the verify report of each fix check and the `Checked` section.
R29,R51,R106 When no round of the own send-back changed a file, the brief also has the line `No round changed a file`: the shipper then makes no commit and no push, and its reply says so.
R112 That brief holds no verify report, since no fix check ran, and says so in their place.
R45,R51 After the shipper's report rewrite it as step 4 of the Send-back section says.
R48 After the own send-back its text ends with one more sentence, after `None.` too, that holds three counts of findings: how many were open at the ship, how many of those the own send-back took up, and how many of those it closed.
R48 When a comment of Max's settled a finding, that sentence names a fourth count: how many he settled.
R53 A failed check of item 5 that comes after its first call, or a read of the comments that failed.
R53 A stop the Send-back section has after a fix round, or the stop of item 8.
R53 A shipper that reports no push though a round changed a file, as after a denied commit or a refused file under `docs/`.
R53,R103 A shipper that stopped on a changed file though its brief has the line `No round changed a file`.
R53,R56 When the section announced the own send-back, the PR gets one reply and one rewrite of the section, both only while its state is `OPEN`.
R58 An end before a fix round rests on the read of item 5. An end after a fix round, or after the shipper was started, reads the state again, in two tries.
R56 The reply goes through `gh pr comment <n> --body-file <file>`, names the reason, and has the marker as its last line.
R115 Write its text with the Write tool to a file in the session scratchpad, never in the repo, where it would be one more changed file.
R56 For an end before the send-back's state was written, the reply says that the pipeline had announced one send-back by itself and that it did not start.
R56 For an end after it, the reply says that the pipeline had started this send-back by itself and that it ended without a ship.
R57 Where the Send-back section already replies on that stop, that reply is this one with those words added, and no second reply follows.
R57 For a rejected push the reply names the fix as a local commit origin lacks and says that the branches have to agree, in place of that section's words on an uncommitted fix.
R130 When `git status --porcelain` prints nothing at that stop, the reply leaves out that section's words on an uncommitted fix.
R53 The rewrite is the script call of step 4 of the Send-back section.
R54 The section's text is the findings open at the ship as the first run named them, because the pushed code still has them, one sentence with the reason,
R55,R129 and one sentence that says what has to hold before a comment on the PR starts the next fix. That is one of these:
R55 A clean tree, after an end that left files changed or a tree that was not clean.
R55 Branches that agree, after a failed fetch or fast-forward, or with a local commit origin lacks, as a rejected push leaves one.
R55 A `gh` that answers, after a repo, a login or comments that could not be read.
R129 Nothing, when none of the lines above applies.
R129 The sentence then says that a comment on the PR starts the next fix.
R59,R60 A PR that is not `OPEN` is none of them: the run writes neither the reply nor the section, and the report says that the section still announces the own send-back.
R59,R60 The same holds for a state that could not be read and for a first call of item 5 that gave no time.
R109 An end after the send-back's state was written sets `stage` to `stopped`.
R105 An own send-back that ends without a ship after it read comments, also one that item 9 ends, sets `briefThrough` back to the time the PR was created, so the brief of the next send-back reads them again.
R105 Its reply, where one is written, and the report name each such comment as taken up and not shipped.
R61 A reply or a rewrite that is denied or fails is named in the report.
EOF
each "pipeline, the rules" <(between "$PIPELINE" "## Rules that hold the whole run" "## The report") <<'EOF'
R1,R4,R5 An open finding is never a reason to stop and wait for Max. A first run then goes on with the own send-back for the findings that wait on no decision of Max's, one and no more. No send-back starts another.
EOF
each "pipeline, the report" <(between "$PIPELINE" "## The report" "Before you write that message") <<'EOF'
R76 A first run that starts the own send-back writes its one line in chat when that send-back starts, and this message once, after it ended.
R76 The message then also names what was open at the ship, that the pipeline started one send-back by itself, how many findings that send-back took up and closed, and what is open now.
R77 It carries the `Checked` section and the stage reports of both runs, the first run's before the own send-back's.
R78 When findings were open and no own send-back started, or it ended without a ship, the message names the reason.
R79 No sentence of it asks Max whether the pipeline should fix a finding. A decision finding is written as an action item with the pipeline's pick.
R116 One that a fix round recorded as a blocker is written as that action item, and not again among the blockers.
R117 When a comment of Max's settled a finding, it also names how many he settled.
R153 After a check of step 2 of the Send-back section that did not pass, the run has not read the PR text for open findings: the message never says that the PR names none, but names what the run's own checks left open and has the sentence that step 4 of that section gives.
R171,R172 When the carried findings are not known, as step 4 of that section says, the message never says that the PR names none either: it names what the run's own checks left open and says that the carried findings are not known.
R160 A comment send-back that shipped with no fix round because no comment was an item has no verify run: the message says in that place that no verify run ran in this run, and that it is because no comment was an item.
EOF

each "README, the pipeline skill" <(opens "$ROOT/README.md" '**Skills** (`skills/`)') <<'EOF'
R89 A finding still open after the last check is named at the top of the PR. A first run that ships with such findings then starts one send-back by itself for those that wait on no decision of Max's.
EOF
each "README, unattended work" <(opens "$ROOT/README.md" "Unattended:") <<'EOF'
R89 A first run that ships with open findings starts one send-back by itself, in the same turn, for those that wait on no decision of Max's.
R146 A comment starts a send-back on the same PR, one more commit and a reply, or a reply alone when no fix round has anything to do.
EOF
each "README, the shipper" <(opens "$ROOT/README.md" '**Agents** (`agents/`)') <<'EOF'
R149 or on a send-back one more commit and a reply, or the reply alone when its brief says no file was changed,
R90 with the findings still open named first, and the reply of a send-back the pipeline started by itself starts with who started it)
EOF
each "README, the run card" <(opens "$ROOT/README.md" '**Mod** (`hooks/register.tsx`') <<'EOF'
R93 The run card shows the latest run with a badge, the words `own send-back` when the pipeline started that send-back by itself, its time, tokens, fix rounds, blockers and PR
EOF
each "README, the band" <(opens "$ROOT/README.md" '**Mod** (`hooks/register.tsx`') <<'EOF'
R85 in at most three rows: the feature, the words `own send-back` for a send-back the pipeline started by itself, its time, tokens, fix rounds and blockers
EOF
each "plugin README, the watcher" <(opens "$PLUGIN/README.md" "- The session that ran a pipeline watches that run's PR") <<'EOF'
R91 at most three per PR, where only send-backs a comment started count. A send-back the run starts itself is none of them.
EOF
each "plugin README, the run card" <(opens "$PLUGIN/README.md" "- The run card shows the latest run") <<'EOF'
R92 The title row of a send-back the pipeline started by itself has the words `own send-back` right after the badge, while it runs and after it ended.
EOF

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
