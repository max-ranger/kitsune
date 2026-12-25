#!/bin/bash
# Tests scripts/vendor-pstack.sh on small trees it builds itself, and runs its check on the repo's own files.
#   bash claude/plugins/kitsune/tests/vendor-pstack.test.sh
SCRIPT="$(cd "$(dirname "$0")/../scripts" && pwd)/vendor-pstack.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-pstack.XXXXXX")
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_CEILING_DIRECTORIES="$T"
PASS=0; FAIL=0
check() {  # check <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}
says() {  # says <label> <text>: the last run's stderr holds the text
  if grep -qF -e "$2" "$T/err"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want in stderr: %s\n  got: %s\n' "$1" "$2" "$(cat "$T/err")"; fi
}

# ── the fixture: $T/base is a git repository that stands in for upstream. Its folder copy/ is the target,
# inside the work tree, because only there do the attributes apply that hide a changed line ending. ──
B="$T/base"; P1=skills/principle-one-thing/SKILL.md; P2=skills/principle-say-it-twice/SKILL.md; P3=skills/principle-short-name/SKILL.md
git init -q -b main "$B"
mkdir -p "$B/pstack/skills/mode" "$B/copy"
printf '* text=auto eol=lf\n' > "$B/.gitattributes"
printf 'the licence\n' > "$B/pstack/LICENSE"
for p in $P1 $P2 $P3; do mkdir -p "$B/pstack/$(dirname $p)"; printf 'the text of\n%s\n' "$p" > "$B/pstack/$p"; done
{ printf 'Name what you used.\n\n## Index\n\n'
  printf -- '- **One Thing.** Do one.\n- **Say-It, Twice!** Do two.\n- **A Longer Title** (**principle-short-name**). Do three.\n'; } > "$B/pstack/skills/mode/SKILL.md"
git -C "$B" add -A
git -C "$B" -c user.name=t -c user.email=t@example.invalid commit -q -m "chore: start"
id() { git -C "$B" ls-tree HEAD -- "pstack/$1" | cut -d' ' -f3 | cut -f1; }
sum() { sed -n "$1" "$B/pstack/skills/mode/SKILL.md" | shasum -a 256 | cut -d' ' -f1; }
{ printf '# the pin\ncommit %s\n' "$(git -C "$B" rev-parse HEAD)"
  for p in LICENSE $P1 $P2 $P3; do printf 'blob %s %s\n' "$(id "$p")" "$p"; done
  printf 'sha256 %s skills/mode/SKILL.md 1\nsha256 %s skills/mode/SKILL.md 3-7\n' "$(sum 1p)" "$(sum 3,7p)"; } > "$B/manifest"
cp "$B/manifest" "$B/copy/manifest.txt"
( cd "$B/pstack" && cp -R LICENSE "$B/copy/" && for p in $P1 $P2 $P3; do mkdir -p "$B/copy/$(dirname $p)"; cp $p "$B/copy/$p"; done )
{ printf '# Our words\n\n<!-- pstack:begin skills/mode/SKILL.md 1 -->\n'; sed -n 1p "$B/pstack/skills/mode/SKILL.md"
  printf '<!-- pstack:end -->\n\n<!-- pstack:begin skills/mode/SKILL.md 3-7 -->\n'; sed -n 3,7p "$B/pstack/skills/mode/SKILL.md"
  printf '<!-- pstack:end -->\n'; } > "$B/rule.md"

N=0
fresh() { N=$((N + 1)); W="$T/w$N"; cp -R "$B" "$W"; D="$W/copy"; M="$D/manifest.txt"; R="$W/rule.md"; }  # one case, one copy of the fixture
AS=''  # how the folder of copies is spelled on the command line, when not as $D
run_check() { ( cd "$W" && bash "$SCRIPT" check "${AS:-$D}" "$R" ) >"$T/out" 2>"$T/err"; rc=$?; }
spelled() { AS="$D$1"; shift; "$@"; AS=''; }  # spelled <tail> <command...>: that run names the folder with the tail added
oddly() { mv "$D" "$W/co"$'\n'"py"; D="$W/co"$'\n'"py"; M="$D/manifest.txt"; }  # the folder gets a line break in its name
one_line() { check "$1, one line and no other" 1 "$(grep -c '' "$T/err")"; }  # a message of the shell or of a tool would add lines
swap() { sed "$1" "$2" > "$T/swap" && cp "$T/swap" "$2"; }  # swap <sed script> <file>

# ── check: what passes ──
fresh; run_check
check "check: the fixture as built" 0 "$rc"
check "check: it prints no reason then" "" "$(cat "$T/err")"
bash "$SCRIPT" check 2>"$T/err"; rc=$?
check "check: the repo's own files" "0 " "$rc $(head -3 "$T/err")"
# The check writes no file, not even a temporary one. It passes when the caller's umask takes the owner's
# read bit, and when no file can take a byte. That run's stderr goes through a pipe for the same reason.
fresh; was=$(umask); umask 0400; run_check; umask "$was"
check "check: under the umask 0400" "0 " "$rc $(cat "$T/err")"
fresh; ( cd "$W" && ulimit -f 0 && bash "$SCRIPT" check "$D" "$R" 2>&1 >/dev/null ) | cat > "$T/err"; rc=${PIPESTATUS[0]}
check "check: where no file can take a byte" "0 " "$rc $(cat "$T/err")"

# The pin, written out here: the check reads the manifest, so a file and its line that leave together pass it.
# A re-sync brings these lines in step with the manifest.
PIN="$(dirname "$0")/../references/pstack/manifest.txt"
pinned() { check "the repo's pin: $1" "$2" "$(grep -xF -e "$2" "$PIN")"; }  # pinned <label> <whole line>
pinned "the commit" 'commit 6e5454d3122958dd6a90e7299668a37cf2440ec3'
pinned "the licence file" 'blob 6b5400237fdf6545be0b8fae370d6f2fcff8fb25 LICENSE'
pinned "the benchmark checklist" 'blob 88546fa684c003625a13d61b975ced97b8fcb90e skills/benchmark-checklist/SKILL.md'
pinned "line 15 of the mode file" 'sha256 6239114711b5396589570942a06a0a4311e975426b5dcc3b7e544057e3a18c29 skills/poteto-mode/SKILL.md 15'
pinned "lines 31 to 72 of the mode file" 'sha256 c1dd514fabc3890e5792491d00260873592510b57e8d2cd489e5d1f24cbdd182 skills/poteto-mode/SKILL.md 31-72'

# ── the repo's playbooks: the copies, the rule that indexes them, the names reference and the files that point at them ──
# Every loop runs over a list written out here, so a folder or a file that is gone fails.
PLUGIN="$(dirname "$0")/.."; REPO="$PLUGIN/../../.."
COPIES="$PLUGIN/references/pstack"; MODE="$COPIES/skills/poteto-mode"
INDEX="$REPO/claude/rules/pstack-playbooks.md"; NAMES="$PLUGIN/references/pstack-names.md"; TEMPLATE="$PLUGIN/references/plan-template.md"
pinned "the playbook authoring-a-skill" 'blob 8c5a55a44f5e95bba92f652da0ac87e941c49538 skills/poteto-mode/playbooks/authoring-a-skill.md'
pinned "the playbook autonomous-run" 'blob 853f9ecad2531610c4df1d8caf3621cb29240d6d skills/poteto-mode/playbooks/autonomous-run.md'
pinned "the playbook bug-fix" 'blob 0e9e734ed6e940a7ac512befb73f03bb7e6a150c skills/poteto-mode/playbooks/bug-fix.md'
pinned "the playbook feature" 'blob 27d76a56eb074ed1d8910b289b318d1aa0b80c0a skills/poteto-mode/playbooks/feature.md'
pinned "the playbook hillclimb" 'blob dbcff8f923eab39976bb2e34b89b328d4385e825 skills/poteto-mode/playbooks/hillclimb.md'
pinned "the playbook investigation" 'blob 854d56f69388e24d0d9262cb6b545e1484873ca1 skills/poteto-mode/playbooks/investigation.md'
pinned "the playbook multi-phase-plan" 'blob 8ddcfc7aec9ab5fc5962b1037d58880e09ca7307 skills/poteto-mode/playbooks/multi-phase-plan.md'
pinned "the playbook pause-safely" 'blob 9d1c5f8303976fff40de099f7f28185909430c11 skills/poteto-mode/playbooks/pause-safely.md'
pinned "the playbook perf-issue" 'blob f5264c29516b7c6b63369369f58e07c8db5c0773 skills/poteto-mode/playbooks/perf-issue.md'
pinned "the playbook prototype" 'blob 18bedc7e9249d180f9198d5b4b13e3817d41d281 skills/poteto-mode/playbooks/prototype.md'
pinned "the playbook refactoring" 'blob d4db06bb057f7b8a7df68d90896d9078a0656938 skills/poteto-mode/playbooks/refactoring.md'
pinned "the playbook runtime-forensics" 'blob 8364ce4f1e7b0fd006f06c4bd0f70f68a902cdaf skills/poteto-mode/playbooks/runtime-forensics.md'
pinned "the playbook session-pickup" 'blob fcde2b226265e3597b9ca8681864aa7e0868e464 skills/poteto-mode/playbooks/session-pickup.md'
pinned "the playbook trace-forensics" 'blob 2aec6f16451cc939348ac65fb90aaa77d431cefa skills/poteto-mode/playbooks/trace-forensics.md'
pinned "the playbook visual-parity" 'blob 248830ec74a593fc22143a842026388f92f1b9f4 skills/poteto-mode/playbooks/visual-parity.md'
for name in autopilot-full autopilot-stack babysit eval opening-a-pr shipping worktree-cleanup; do
  check "playbooks: $name is not copied" "" "$(find "$COPIES" -name "$name.md")"
done

pointers() { grep -ohE 'playbooks/[a-z-]+\.md' "$@" 2>/dev/null | sort -u; }  # pointers <file>...: each distinct one, a line each
AMONG='playbooks/autonomous-run.md playbooks/hillclimb.md playbooks/perf-issue.md playbooks/prototype.md'  # a re-sync brings it in step
check "playbooks: the pointers the copies hold" "$AMONG" "$(pointers "$MODE"/playbooks/*.md | paste -sd ' ' -)"
for p in $AMONG; do check "playbooks: a copy names $p, which is copied" yes "$([ -f "$MODE/$p" ] && echo yes)"; done

while IFS='|' read -r name words; do
  line=$(grep -E "^- \`playbooks/$name\.md\`: [A-Za-z]" "$INDEX" 2>/dev/null)
  check "playbooks: the index rule has a line for $name" 1 "$(printf '%s' "$line" | grep -c '')"
  check "playbooks: the index rule says which work $name fits" yes "$(printf '%s' "$line" | grep -qF -e "$words" && echo yes)"
done <<'EOF'
authoring-a-skill|Writing or changing
autonomous-run|without Max
bug-fix|fault
feature|new behaviour
hillclimb|many attempts
investigation|no code change
multi-phase-plan|more than one pull request
pause-safely|says to pause
perf-issue|too slow
prototype|throwaway
refactoring|keep behaviour
runtime-forensics|running process
session-pickup|Taking over
trace-forensics|capture
visual-parity|look the same
EOF
check "playbooks: the index rule opens with its heading, so no path filter stands before it" "# pstack's playbooks" "$(head -1 "$INDEX" 2>/dev/null)"
check "playbooks: the index rule holds no marked block" 0 "$(grep -cF 'pstack:begin' "$INDEX" 2>/dev/null)"
holds() { check "$1" yes "$(grep -qF -e "$3" "$2" && echo yes)"; }  # holds <label> <file> <words>: one line of the file has the words
# The folders are literals: a pointer is looked up by its last part, so a wrong folder in front of it would not show there.
holds "playbooks: the index rule names the folder of the copies" "$INDEX" '`~/Code/kitsune/claude/plugins/kitsune/references/pstack/skills/poteto-mode/`'
holds "playbooks: the index rule names the names reference" "$INDEX" '`~/Code/kitsune/claude/plugins/kitsune/references/pstack-names.md`'
holds "playbooks: the index rule says what outranks a playbook" "$INDEX" "A rule, a repo's \`AGENTS.md\`, a gate, a skill's own steps and an agent's own file outrank a pstack playbook"
lost() {  # lost <file>...: the pointers in these files that lead to no copy. Files without any pointer are a finding too
  local p all; all=$(pointers "$@"); [ -n "$all" ] || echo "no pointer found"
  for p in $all; do [ -f "$MODE/$p" ] || echo "$p"; done
}
check "playbooks: every pointer in Kitsune's own files is copied" "" "$(lost "$INDEX" "$NAMES" "$TEMPLATE" "$PLUGIN"/agents/*.md "$PLUGIN"/skills/*/SKILL.md "$REPO/AGENTS.md")"

check "names reference: it is a file" yes "$([ -f "$NAMES" ] && echo yes)"
check "names reference: it is not among the copies" "" "$(find "$COPIES" -name pstack-names.md)"
while IFS= read -r key; do
  # One row has the key in its first cell and words in the cells for a pipeline run and for a session.
  check "names reference: a full row for $key" 1 "$(awk -F'|' -v key="$key" 'index($2, key) && $3 ~ /[A-Za-z]/ && $4 ~ /[A-Za-z]/' "$NAMES" 2>/dev/null | grep -c '')"
done <<'EOF'
model id
your configured model
Subagents section
reasoning level
Delegate to a subagent
parallel subagents
one owner per worktree
/loop
control skill
AskQuestion
ask the user
operator
Opening a PR
a measurement cited in the PR
stacked PRs
The commit lines
wip:
Revert the change in full
keep or revert
merged
a merge as part of a condition
architect
interrogate
arena
tdd
why
unslop
figure-it-out
show-me-your-work
create-skill
benchmark-checklist
a principle by name
principle-
poteto-mode
Non-negotiables
Autonomy
babysit
title as a route
agent-transcripts
~/.cursor/projects
a cloud agent's URL
/tmp/
image diff
throughput checkpoint
live process
its own PR
EOF
while IFS= read -r words; do
  check "names reference: a fixed point says: $words" 1 "$(grep '^- ' "$NAMES" 2>/dev/null | grep -cF -e "$words")"
done <<'EOF'
A rule, a repo's `AGENTS.md`, a gate, a skill's own steps and an agent's own file outrank a playbook
The builder never commits. The shipper and the `pr` skill own the commits and the pull request.
Nobody but Max merges.
A pipeline agent asks nobody.
two fix rounds and one more for nits alone, and three failed attempts at one failing signal end a step.
An attempt a hillclimb rejects is no failed attempt while its harness and its regression gate still run green.
The plan names the target and the most attempts such a step gets
a plan that names no ceiling is a blocker.
No code is committed before its review.
A pause makes no `wip:` commit of code that was not reviewed: the resume note carries the state and the edits stay in the working tree.
A pull request closes its own nits and small gaps.
A session reads only the transcripts of its own workspace, never another
Nothing is injected into or changed in a running process the session did not start.
A process Max named in the session is the one exception.
Nothing is injected into or changed in a production system, also when Max named the process.
stop only a process you started yourself. Any other load stays
name the load in your reply.
A word such as "mandatory" or "no skip" in a playbook lifts none of these.
EOF
while IFS='|' read -r key column words; do
  # Column 3 is the cell for a pipeline run, column 4 the cell for a session.
  check "names reference: the row of $key, column $column, says: $words" 1 "$(awk -F'|' -v key="$key" -v column="$column" -v words="$words" 'index($2, key) && index($column, words)' "$NAMES" 2>/dev/null | grep -c '')"
done <<'EOF'
a measurement cited in the PR|3|The shipper opens the feature's one pull request through the `pr` skill.
a measurement cited in the PR|3|A measurement a playbook wants cited there goes into `rulings.md` as a row
a measurement cited in the PR|3|the decision is the change that was kept
a measurement cited in the PR|3|the why holds the number before, the number after and the command that measured them.
a measurement cited in the PR|3|The shipper puts that table into the pull request it opens
a measurement cited in the PR|3|in a send-back the row reaches the pull request in the commit.
a measurement cited in the PR|3|It never sees the builder's report.
a measurement cited in the PR|4|The `pr` skill.
a measurement cited in the PR|4|One pull request per feature
a measurement cited in the PR|4|unless Max asked for more.
The commit lines|3|Its report keeps the order, the failing output before the passing one. The shipper makes one commit for the whole feature
Revert the change in full|3|by reversing its own edits. Never with `git checkout`, `git restore`, `git stash` or `git reset`
Revert the change in full|4|The same while the work is uncommitted.
benchmark-checklist|3|stop only a process you started yourself.
/tmp/|4|The day's session note in the brain (`sessions/`), whenever another session may resume
/tmp/|4|bm tool edit --command append --project brain
/tmp/|4|bm tool write --project brain
/tmp/|4|an existing note never written over
/tmp/|4|A file in the session scratchpad only when this same session resumes.
its own PR|3|A small gap inside the feature is closed in the same change.
its own PR|3|Anything else is a follow-up named in the report and in a row of `rulings.md`.
its own PR|3|The shipper puts that table into the pull request it opens
its own PR|3|in a send-back the row reaches the pull request in the commit.
its own PR|4|A small gap inside the task is closed in the same change.
its own PR|4|Anything else is a follow-up the session names in its pull request
its own PR|4|or in its reply when it opens none
its own PR|4|A second pull request only when Max asked.
EOF
holds "names reference: Shipping and Autopilot-full merge" "$NAMES" '- Shipping, Autopilot-full: the pipeline, which ends at a published pull request. They merge, and here Max merges.'
holds "names reference: Autopilot-stack does not merge" "$NAMES" "- Autopilot-stack: the pipeline too. It is Autopilot-full's run without the merge, over several pull requests. A pipeline run ends at one."

wired() { check "wiring: $1, $2, $3" yes "$(grep -F -e "$2" "$PLUGIN/$1" | grep -qF -e "$3" && echo yes)"; }  # wired <file> <pointer> <words on the same line>
# shellcheck disable=SC2016 # the engine fills the variable, the file holds its name
ROOT='${CLAUDE_PLUGIN_ROOT}/references'; FOLDER="$ROOT/pstack/skills/poteto-mode"
for file in agents/builder.md agents/verifier.md agents/reviewer.md skills/diagnosing-bugs/SKILL.md skills/feature/SKILL.md; do
  wired "$file" "$ROOT/pstack-names.md" 'pstack-names.md'
  wired "$file" "$FOLDER/" 'poteto-mode/'
done
wired references/plan-template.md 'pstack-names.md' '`pstack-names.md` next to this file'
wired references/plan-template.md 'pstack/skills/poteto-mode/' 'next to this file under `pstack/skills/poteto-mode/`'
wired agents/builder.md playbooks/refactoring.md 'changes structure'
wired agents/builder.md playbooks/bug-fix.md 'corrects a fault'
wired agents/builder.md playbooks/perf-issue.md 'measured number'
wired agents/builder.md playbooks/hillclimb.md 'many attempts'
wired agents/builder.md playbooks/visual-parity.md 'look the same'
wired agents/builder.md 'Whatever a playbook says' 'you commit nothing, open no pull request, start no subagent and ask nobody'
wired agents/builder.md 'An attempt a playbook tells you to revert' 'by reversing its own edits, never with `git checkout`, `git restore`, `git stash` or `git reset`'
wired agents/verifier.md playbooks/perf-issue.md 'measured number'
wired agents/verifier.md "$ROOT/pstack/skills/benchmark-checklist/SKILL.md" 'measured number'
wired agents/verifier.md playbooks/visual-parity.md 'looks as it did before'
wired agents/verifier.md 'A playbook shapes how you measure' 'you stop no process you did not start yourself'
wired skills/diagnosing-bugs/SKILL.md playbooks/bug-fix.md 'reproduction'
wired skills/diagnosing-bugs/SKILL.md playbooks/perf-issue.md 'performance drop'
wired skills/diagnosing-bugs/SKILL.md playbooks/runtime-forensics.md 'running process'
wired skills/diagnosing-bugs/SKILL.md playbooks/trace-forensics.md 'capture'
wired skills/feature/SKILL.md "$FOLDER/playbooks/prototype.md" 'throwaway run'
wired skills/feature/SKILL.md "$FOLDER/playbooks/feature.md" 'Before writing'
wired skills/feature/SKILL.md "$FOLDER/playbooks/multi-phase-plan.md" 'more than one pull request'
wired skills/feature/SKILL.md 'Before writing' 'A pipeline run builds one pull request, so the plan covers the first one'
wired skills/feature/SKILL.md 'the later ones are follow-ups' "in the spec's \`Out of scope\` section and in a row of \`rulings.md\`"
wired skills/feature/SKILL.md 'Before writing' 'Where a playbook and this skill differ, this skill holds: the build follows in the same turn unless Max said "shape only", and nothing waits for a second go.'
wired references/plan-template.md playbooks/refactoring.md 'keeps behaviour'
wired references/plan-template.md playbooks/hillclimb.md 'the most attempts'
wired references/plan-template.md 'A hillclimb step names its bounds' 'names the metric, the target and the most attempts it gets'
wired references/plan-template.md 'A hillclimb step names its bounds' 'Without that ceiling the builder records a blocker.'
wired references/plan-template.md playbooks/multi-phase-plan.md 'More than one pull request'
wired references/plan-template.md 'More than one pull request' 'A pipeline run builds one pull request, so the plan covers the first one'
wired references/plan-template.md 'name the later pull requests as follow-ups' "in the spec's \`Out of scope\` section and in one row of \`rulings.md\`"
wired references/plan-template.md playbooks/feature.md 'more than one agent'

# ── check: a copied file that is not upstream's ──
fresh; swap 's/text/test/' "$D/$P1"; run_check
check "check: one byte changed" 1 "$rc"; says "check: one byte changed, its path" "$P1"
fresh; swap $'s/$/\r/' "$D/$P1"; run_check
check "check: other line endings" 1 "$rc"; says "check: other line endings, its path" "$P1"
fresh; rm "$D/$P2"; run_check
check "check: a file is gone" 1 "$rc"; says "check: a file is gone, its path" "$P2"
fresh; mv "$D/LICENSE" "$W/elsewhere"; ln -s "$W/elsewhere" "$D/LICENSE"; run_check
check "check: a link to the same bytes" 1 "$rc"; says "check: a link to the same bytes, its path" "LICENSE"
fresh; rm "$D/LICENSE"; mkdir "$D/LICENSE"; run_check
check "check: a folder in a file's place" 1 "$rc"; says "check: a folder in a file's place, its path" "LICENSE"

# ── check: what the manifest does not name ──
fresh; echo x > "$D/skills/extra.md"; run_check
check "check: an extra file" 1 "$rc"; says "check: an extra file, its path" "skills/extra.md"
fresh; ln -s nowhere "$D/skills/dangling"; run_check
check "check: an extra link" 1 "$rc"; says "check: an extra link, its path" "skills/dangling"
fresh; echo x > "$D/two"$'\n'"lines"; run_check
check "check: a line break in a name" 1 "$rc"; says "check: a line break in a name is escaped" 'two\nlines'
check "check: a line break in a name draws no line" 0 "$(grep -c '^lines' "$T/err")"
# A folder the manifest does not need is a finding by its own name, whatever its mode and whatever it holds.
fresh; shut="$D/skills/shut"$'\r\n\e'"[2J"; mkdir "$shut"; echo x > "$shut/hidden"; chmod 000 "$shut"; run_check; chmod 700 "$shut"
check "check: an extra folder that cannot be listed" 1 "$rc"; says "check: an extra folder that cannot be listed, its name escaped" 'shut\r\n\E[2J'
check "check: an extra folder that cannot be listed, one line" 1 "$(grep -c '' "$T/err")"
# A folder that can be read and not entered: find exits 0 on it and lists nothing.
for mode in 444 400 600; do
  fresh; mkdir "$D/skills/closed"; echo x > "$D/skills/closed/hidden"; chmod "$mode" "$D/skills/closed"; run_check; chmod 700 "$D/skills/closed"
  check "check: an extra folder at mode $mode" 1 "$rc"; says "check: an extra folder at mode $mode, its name" "skills/closed"
done
fresh; mkdir "$D/skills/principle-empty"; run_check
check "check: an extra empty folder" 1 "$rc"; says "check: an extra empty folder, its name" "vendor-pstack: skills/principle-empty "
# A folder the manifest needs, which can be entered and not listed: its files pass and it may hold more.
fresh; echo x > "$D/skills/hidden"; chmod 111 "$D/skills"; run_check; chmod 700 "$D/skills"
check "check: a needed folder that cannot be listed" 1 "$rc"; says "check: a needed folder that cannot be listed, the reason" "stops the listing"
fresh; mv "$D/skills" "$W/elsewhere"; ln -s "$W/elsewhere" "$D/skills"; run_check
check "check: a link in place of a needed folder" 1 "$rc"; says "check: a link in place of a needed folder, its name" "vendor-pstack: skills "
fresh; mv "$D" "$W/elsewhere"; ln -s "$W/elsewhere" "$D"; run_check
check "check: a link in place of the folder of copies" 1 "$rc"; says "check: a link in place of the folder of copies, its name" "$D "
# The folder is judged by its own name. A slash, a dot or two dots at the end would show the folder behind a link.
for tail in / //; do
  fresh; mv "$D" "$W/elsewhere"; ln -s "$W/elsewhere" "$D"; spelled "$tail" run_check
  check "check: a link as the folder of copies, spelled with $tail" 1 "$rc"; says "check: a link as the folder of copies, spelled with $tail, the reason" "$D is a link"
done
for tail in /. /./ /..; do
  fresh; mv "$D" "$W/elsewhere"; ln -s "$W/elsewhere" "$D"; spelled "$tail" run_check
  check "check: a link as the folder of copies, spelled with $tail" 1 "$rc"; says "check: a link as the folder of copies, spelled with $tail, the reason" "ends in . or .."
  one_line "check: a link as the folder of copies, spelled with $tail"
done
fresh; spelled / run_check
check "check: a folder of copies spelled with a slash" "0 " "$rc $(cat "$T/err")"

# ── check: the two blocks of the rule file ──
fresh; swap 's/Do two/Do too/' "$R"; run_check
check "check: the index block changed" 1 "$rc"; says "check: the index block changed, which" "skills/mode/SKILL.md\\ 3-7"
fresh; swap 's/what you used/what you read/' "$R"; run_check
check "check: the one-line block changed" 1 "$rc"; says "check: the one-line block changed, which" "skills/mode/SKILL.md\\ 1"
fresh; swap '/pstack:begin.* 1 -->/d' "$R"; run_check
check "check: a begin marker is gone" 1 "$rc"; says "check: a begin marker is gone, which" "skills/mode/SKILL.md\\ 1"
fresh; swap '$d' "$R"; run_check
check "check: the last end marker is gone" 1 "$rc"; says "check: the last end marker is gone, which" "skills/mode/SKILL.md\\ 3-7"
fresh; rm "$R"; run_check
check "check: no rule file" 1 "$rc"; says "check: no rule file, its name" "rule.md"
fresh; printf '<!-- pstack:begin skills/mode/SKILL.md 80 -->\nsmuggled\n<!-- pstack:end -->\n' >> "$R"; run_check
check "check: a marked block no line pins" 1 "$rc"; says "check: a marked block no line pins, which" 'skills/mode/SKILL.md\ 80'

# ── check: the index and the folders lead to each other ──
fresh; rm -r "$D/skills/principle-say-it-twice"; swap '/say-it-twice/d' "$M"; run_check
check "check: an entry without a folder" 1 "$rc"; says "check: an entry without a folder, which" "principle-say-it-twice"
fresh; mkdir "$D/skills/principle-unnamed"; cp "$D/$P1" "$D/skills/principle-unnamed/SKILL.md"
printf 'blob %s skills/principle-unnamed/SKILL.md\n' "$(id $P1)" >> "$M"; run_check
check "check: a folder no entry names" 1 "$rc"; says "check: a folder no entry names, which" "principle-unnamed"
fresh; swap 's/principle-short-name/principle-one-thing/' "$R"
swap "s/^sha256 .* 3-7\$/sha256 $(sed -n '/^## Index/,/^- .*three/p' "$R" | shasum -a 256 | cut -d' ' -f1) skills\/mode\/SKILL.md 3-7/" "$M"; run_check
check "check: two entries for one folder" 1 "$rc"; says "check: two entries for one folder, which" "principle-one-thing"

# ── the manifest itself: both commands refuse it before they read or write a file ──
CLONE="$B"
run_copy() { ( cd "$W" && bash "$SCRIPT" copy "$CLONE" "${AS:-$D}" ) >"$T/out" 2>"$T/err"; rc=$?; }
empty() { fresh; rm -r "$D/LICENSE" "$D/skills"; }  # a target that holds the manifest and nothing else
files() { ( cd "$1" && find . ! -type d | sort | tr '\n' ' ' ); }
ONE=$(id LICENSE)
refused() {  # refused <label> <sed script for the manifest> <text in the reason>
  # The copied file is broken too: a reason that names it would show that the check read on.
  fresh; swap "$2" "$M"; echo broken > "$D/$P1"; run_check
  check "check: $1" 1 "$rc"; says "check: $1, the reason" "$3"
  check "check: $1, no file is read" 0 "$(grep -c 'one-thing' "$T/err")"
  empty; swap "$2" "$M"; before=$(files "$W"); run_copy
  check "copy: $1" 1 "$rc"; says "copy: $1, the reason" "$3"
  check "copy: $1, nothing is written" "$before" "$(files "$W")"
}
refused "a path with a .. part" "s|$ONE LICENSE|$ONE skills/../../out|" 'skills/../../out'
refused "a path that is .." "s|$ONE LICENSE|$ONE ..|" "$ONE\\ .."
refused "a path that starts with a slash" "s|$ONE LICENSE|$ONE $T/out|" "$T/out"
refused "a path with a space" "s|$ONE LICENSE|$ONE a b|" 'a\ b'
refused "a path with a control character" "s|$ONE LICENSE|$ONE a"$'\r'"b|" 'a\rb'
refused "a .. part in a sha256 line" "s|skills/mode/SKILL.md 1\$|../mode 1|" '../mode'
refused "a line of an unknown kind" "s|^# the pin|tag v1|" 'tag\ v1'
refused "an empty line" "s|^# the pin||" 'line 1'
refused "an id of 39 characters" "s|blob ${ONE%?}.|blob ${ONE%?}|" "${ONE%?}\\ LICENSE"
refused "a hash of 63 characters" 's|^sha256 .|sha256 |' 'sha256'
refused "a commit of 39 characters" 's|^commit .|commit |' 'commit'
refused "no commit line" '/^commit/d' 'commit'
refused "two commit lines" "s|^# the pin|commit $(git -C "$B" rev-parse HEAD)|" 'commit'
# A manifest that is there and cannot be read: the script's own reason, and no error of the shell with the bare path.
fresh; oddly; chmod 000 "$M"; run_check; chmod 600 "$M"
check "check: a manifest that cannot be read" 1 "$rc"; says "check: a manifest that cannot be read, its path escaped" 'co\npy/manifest.txt'
says "check: a manifest that cannot be read, the reason" "cannot be read"; one_line "check: a manifest that cannot be read"
empty; oddly; chmod 000 "$M"; before=$(files "$W"); run_copy; chmod 600 "$M"
check "copy: a manifest that cannot be read" 1 "$rc"; says "copy: a manifest that cannot be read, its path escaped" 'co\npy/manifest.txt'
one_line "copy: a manifest that cannot be read"; check "copy: a manifest that cannot be read, nothing is written" "$before" "$(files "$W")"

# ── copy: the files land with the bytes upstream's tree names ──
bytes() { ( cd "$1" && for p in LICENSE $P1 $P2 $P3; do cksum "$p"; done ) 2>&1; }
WANT=$(bytes "$B/pstack")
empty; run_copy
check "copy: exit 0" 0 "$rc"
check "copy: the committed bytes" "$WANT" "$(bytes "$D")"
check "copy: these files and no others" "./LICENSE ./manifest.txt ./$P1 ./$P2 ./$P3 " "$(files "$D")"
run_check
check "copy: the check passes on it" 0 "$rc"

touch -t 202001010000 "$D/LICENSE" "$D/$P1" "$D/$P2" "$D/$P3"
stamps() { ( cd "$D" && find . ! -type d -exec ls -lT {} + | sort ); }
before=$(stamps); run_copy
check "copy: a second one exits 0" 0 "$rc"
check "copy: a second one changes no file" "$before" "$(stamps)"
echo broken > "$D/$P1"; run_copy
check "copy: a changed target file is upstream's again" "0 $WANT" "$rc $(bytes "$D")"

git clone -q "$B" "$T/dirty"; CLONE="$T/dirty"
echo changed > "$CLONE/pstack/$P1"; echo changed > "$CLONE/pstack/$P2"; git -C "$CLONE" add "pstack/$P2"; rm "$CLONE/pstack/LICENSE"
empty; run_copy
check "copy: changed, staged and deleted files in the clone do not count" "0 $WANT" "$rc $(bytes "$D")"
git -C "$CLONE" -c user.name=t -c user.email=t@example.invalid commit -q -am "chore: later"
empty; run_copy
check "copy: a later commit in the clone does not count" "0 $WANT" "$rc $(bytes "$D")"
CLONE="$B"

# ── copy: what it refuses, with nothing written ──
stays() {  # stays <label> <text in the reason>: run the copy, which fails and leaves every file as it was
  before=$(files "$W"; bytes "$D"); run_copy
  check "copy: $1" 1 "$rc"; says "copy: $1, the reason" "$2"
  check "copy: $1, nothing is written" "$before" "$(files "$W"; bytes "$D")"
}
empty; swap 's/^commit .*/commit 1111111111111111111111111111111111111111/' "$M"; stays "a commit the clone does not hold" 1111111111111111111111111111111111111111
empty; swap "s|^blob .* $P2|blob $ONE $P2|" "$M"; stays "another id than the tree's" "$P2"
empty; swap "s| $P3\$| skills/gone.md|" "$M"; stays "a path the tree does not have" "skills/gone.md"
mkdir "$T/plain"; CLONE="$T/plain"; empty; stays "a folder that is no repository" "$T/plain"
CLONE="$T/missing"; empty; stays "a clone that is not there" "$T/missing"
CLONE="$T/no"$'\n'"such"; empty; stays "a clone with a line break in its name" 'no\nsuch'
CLONE="$B"
empty; mkdir "$W/away"; ln -s "$W/away" "$D/skills"; stays "a link in place of a target folder" "$P1"
empty; echo mine > "$W/mine"; ln -s "$W/mine" "$D/LICENSE"; stays "a link in place of a target file" LICENSE
check "copy: the file behind the link" mine "$(cat "$W/mine")"
empty; mkdir "$D/LICENSE"; stays "a folder in place of a target file" LICENSE
empty; mkdir "$D/skills"; echo x > "$D/skills/principle-one-thing"; stays "a file in place of a target folder" "$P1"
# The target folder itself is a link. No spelling of it reads as the folder behind the link.
behind() { empty; mv "$D" "$W/real"; ln -s "$W/real" "$D"; }  # the target is a link to a folder that holds the manifest
behind; stays "a link as the target folder" "is a link"
for tail in / //; do behind; spelled "$tail" stays "a link as the target folder, spelled with $tail" "is a link"; done
behind; swap '/^blob /d' "$M"; stays "a link as the target folder and a manifest that names no file" "is a link"
for tail in /. /./ /..; do
  behind; spelled "$tail" stays "a link as the target folder, spelled with $tail" "ends in . or .."
  one_line "copy: a link as the target folder, spelled with $tail"
done
empty; spelled / run_copy
check "copy: a target folder spelled with a slash" "0 $WANT" "$rc $(bytes "$D")"
# A target folder that cannot be written: the script's own reason, and no error of a tool with the bare path.
empty; oddly; chmod 555 "$D"; before=$(files "$W"); run_copy; chmod 700 "$D"
check "copy: a target folder that cannot be written" 1 "$rc"; says "copy: a target folder that cannot be written, its name escaped" "co\\npy' cannot be written"
one_line "copy: a target folder that cannot be written"; check "copy: a target folder that cannot be written, nothing is written" "$before" "$(files "$W")"
# A umask that takes the owner's own bits. The copy still reads, moves and removes what it stages.
# What it writes is the owner's to read and write, and the caller's umask holds for the group and for others.
for mask in 0400:-rw-rw-rw- 0777:-rw-------; do
  mode=${mask#*:}; mask=${mask%:*}
  empty; was=$(umask); umask "$mask"; run_copy; umask "$was"
  # The mode is read first. The chmod after it is the test's own, so that a failed case can be removed.
  got=$(ls -l "$D/LICENSE" 2>/dev/null | cut -c1-10); chmod -R u+rwX "$D" 2>/dev/null
  check "copy: under the umask $mask" "0 $WANT" "$rc $(bytes "$D")"; check "copy: under the umask $mask, it prints nothing" "" "$(cat "$T/err")"
  check "copy: under the umask $mask, no staging folder is left" 0 "$(find "$D" -name '.copy.*' | grep -c '')"
  check "copy: under the umask $mask, the mode of a written file" "$mode" "$got"
done
# A staged file that cannot be filled, as on a full disk. Under this limit the copy makes files and writes no byte.
# The run's stderr goes through a pipe, since the limit would end the script at its first line into a file.
empty; oddly; before=$(files "$W")
( cd "$W" && ulimit -f 0 && bash "$SCRIPT" copy "$CLONE" "$D" 2>&1 >/dev/null ) | cat > "$T/err"; rc=${PIPESTATUS[0]}
check "copy: a staged file that cannot be filled" 1 "$rc"; says "copy: a staged file that cannot be filled, the reason" "co\\npy' cannot be written"
one_line "copy: a staged file that cannot be filled"; check "copy: a staged file that cannot be filled, nothing is written" "$before" "$(files "$W")"
# A replacement in the clone hands out other bytes under the same id.
git clone -q "$B" "$T/replaced"; CLONE="$T/replaced"
git -C "$CLONE" replace "$(id $P1)" "$(id $P2)"
empty; run_copy
check "copy: a replaced object in the clone does not count" "0 $WANT" "$rc $(bytes "$D")"
# An object the clone lost: the files read before it are not written either.
git clone -q --no-local "$B" "$T/lost"; CLONE="$T/lost"
mkdir "$T/packs"; mv "$CLONE"/.git/objects/pack/* "$T/packs/"
for pack in "$T"/packs/*.pack; do git -C "$CLONE" unpack-objects -q < "$pack"; done
lost=$(id $P3); rm -f "$CLONE/.git/objects/${lost:0:2}/${lost:2}"
empty; stays "an object the clone does not hold" "$P3"
# An object that is there and holds another blob's bytes. Asking whether it exists, or whether git reads it,
# would not see that. Only the hash of what the clone gives does.
loose() { printf '%s' "$CLONE/.git/objects/$(id "$1" | cut -c1-2)/$(id "$1" | cut -c3-)"; }
chmod u+w "$(loose $P1)"; cp "$(loose $P2)" "$(loose $P1)"
empty; stays "an object the clone holds with other bytes" "$P1 cannot be read from the clone"
# A partial clone holds the trees and no blob. git would fetch a blob the moment it is read.
git clone -q "$B" "$T/served"; git -C "$T/served" config uploadpack.allowFilter true
git clone -q --filter=blob:none --no-checkout "file://$T/served" "$T/partial"; CLONE="$T/partial"
missing() { git -C "$CLONE" rev-list --objects --missing=print HEAD | grep '^?' | sort | tr '\n' ' '; }  # it does not fetch
lacked=$(missing)
check "copy: the partial clone lacks a blob the manifest names" "?$(id LICENSE)" "$(printf '%s' "$lacked" | tr ' ' '\n' | grep -F "$(id LICENSE)")"
empty; stays "a partial clone without a blob" "cannot be read from the clone"
check "copy: a partial clone without a blob, nothing is fetched" "$lacked" "$(missing)"
# A link in upstream's tree is a blob too, and its bytes are the link's target.
git clone -q "$B" "$T/linked"; CLONE="$T/linked"
commit() { git -C "$CLONE" add -A && git -C "$CLONE" -c user.name=t -c user.email=t@example.invalid commit -q -m "chore: $1"; }
repin() {  # repin: the manifest names the clone's last commit and its id for the licence file
  swap "s/^commit .*/commit $(git -C "$CLONE" rev-parse HEAD)/" "$M"
  swap "s/^blob .* LICENSE\$/blob $(git -C "$CLONE" rev-parse HEAD:pstack/LICENSE) LICENSE/" "$M"
}
rm "$CLONE/pstack/LICENSE"; ln -s skills/mode/SKILL.md "$CLONE/pstack/LICENSE"; commit "a link"
empty; repin; stays "a link in upstream's tree" "LICENSE is no plain file"
rm "$CLONE/pstack/LICENSE"; printf 'the licence\n' > "$CLONE/pstack/LICENSE"; chmod +x "$CLONE/pstack/LICENSE"; commit "an executable"
empty; repin; run_copy
check "copy: an executable file in upstream's tree" "0 $WANT" "$rc $(bytes "$D")"
CLONE="$B"

# ── a wrong call ──
for args in "" "fetch" "copy" "copy a b c" "check a b c"; do
  # shellcheck disable=SC2086 # the words are the arguments
  bash "$SCRIPT" $args >/dev/null 2>"$T/err"; check "a wrong call: '$args'" 2 "$?"; says "a wrong call: '$args', the usage" usage
  one_line "a wrong call: '$args'"
done

# ── an exit that is no finding ──
# Kept in a folder whose name ends in a line break, the script cannot find its own folder. It says that it
# stopped, in one line of its own, and the shell's error with the bare path stays away.
mkdir "$T/odd"$'\n'; cp "$SCRIPT" "$T/odd"$'\n'/vendor-pstack.sh
fresh; bash "$T/odd"$'\n'/vendor-pstack.sh check "$D" "$R" >/dev/null 2>"$T/err"; rc=$?
check "a script that cannot find its own folder" 1 "$rc"; says "a script that cannot find its own folder, the reason" "stopped without a finding"
one_line "a script that cannot find its own folder"

echo "vendor-pstack: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
