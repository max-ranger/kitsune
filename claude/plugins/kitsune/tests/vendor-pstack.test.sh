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
# The three indexes of pstack's texts load with a file of the library, not in every session: each opens
# with the same path filter, and the global CLAUDE.md names them in its Library section.
LIBRARY_FILTER='--- paths: - "**/references/pstack/**" - "**/references/pstack-names.md" ---'
opens() { head -7 "$1" 2>/dev/null | grep . | sed 's/^ *//' | paste -sd ' ' -; }
check "playbooks: the index rule opens with the path filter of the library, then its heading" "$LIBRARY_FILTER # pstack's playbooks" "$(opens "$INDEX")"
check "principles: the index rule opens with the path filter of the library, then its heading" "$LIBRARY_FILTER # Principles" "$(opens "$REPO/claude/rules/principles.md")"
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
`how`
/visualize
blast-radius
bro
correct
create-verification-skill
in-your-own-words
ketchup
maintain-verification-skill
typescript-best-practices
Principles section
commit liberally
one commit per accepted fix
the failing repro before the fix
rebase into small ordered commits
pixel-diff
todo items
CDP eval
hotfix the live code
Bug fix
Feature
Perf issue
Hillclimb
Prototype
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
architect|3|The plan is the shape.
architect|4|The byte copy `pstack/skills/architect/SKILL.md` next to this file, read before the plan
interrogate|3|The pipeline's reviewer does it after the build. The copy is not run.
interrogate|4|The byte copy `pstack/skills/interrogate/SKILL.md` next to this file.
interrogate|4|The phases it takes from the arena skill, which is not copied, are these: start two or three fresh subagents through the Agent tool, each with `isolation: worktree` and one of Claude's models by alias
interrogate|4|run each finding's command again yourself before you keep the finding
arena|3|A copied skill's step that runs an arena is skipped.
arena|4|Where a copied skill asks more than one model the same question, two or three fresh subagents on Claude's models answer it, and you merge their answers
tdd|3|For a fix item with a cheap test path, the byte copy `pstack/skills/tdd/SKILL.md` next to this file.
tdd|3|Where the copy says to add no test, every requirement still keeps its test or its acceptance step.
tdd|4|The byte copy `pstack/skills/tdd/SKILL.md` next to this file, and `~/.claude/rules/testing.md`.
why|3|The byte copy `pstack/skills/why/SKILL.md` next to this file.
why|3|The record is `git log -S`, `git blame`, the pull request's discussion and a search of the brain.
why|4|The same.
figure-it-out|3|Outside a step's scope: a blocker.
figure-it-out|4|The byte copy `pstack/skills/figure-it-out/SKILL.md` next to this file, read in `/kitsune:feature` before the plan when the work fits no playbook
figure-it-out|4|Its checkpoint before a long run is that skill's go, and nothing else waits for Max.
Principles section|3|Its Principles section is `~/.claude/rules/principles.md`.
Principles section|4|Its Principles section is `~/.claude/rules/principles.md`.
`how`|3|Read the code yourself, with Grep, Glob and Read.
`how`|4|The Explore agent for a wide search. Grep, Glob and Read for the rest.
/visualize|3|Not used. A report is text.
/visualize|4|A Mermaid diagram in the reply, or the session's own chart tool. Never an invented number.
blast-radius|3|The byte copy `pstack/skills/<name>/SKILL.md` next to this file, when the agent's own file, or a rule with a path filter that loads for the work, names it. Otherwise it is skipped.
blast-radius|4|The byte copy `pstack/skills/<name>/SKILL.md` next to this file. The rule `~/.claude/rules/pstack-skills.md` says which work it fits.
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

# ── the repo's skills: the copies, the rule that indexes them, the names reference and the files that point at them ──
# Every loop runs over a list written out here, so a folder or a file that is gone fails.
SKILLS="$REPO/claude/rules/pstack-skills.md"
pinned "the page for Claude Code" 'blob 2a59bc80edf61649b22e05cfd07a25bc7f997994 docs/harness/claude-code.md'
pinned "the skill architect" 'blob 0c1a1338ff46497bf9086abab9dd9c44d244cd66 skills/architect/SKILL.md'
pinned "the skill blast-radius" 'blob 1f5c95140597b8aa42fadf165e1aa0bca01639ff skills/blast-radius/SKILL.md'
pinned "the skill bro" 'blob b1701b778639c08bfc306291d70170c525c66a68 skills/bro/SKILL.md'
pinned "the skill correct" 'blob c45e06f48a0982ae19f92c6e83a8cd05988097a3 skills/correct/SKILL.md'
pinned "the skill create-verification-skill" 'blob 140d033a001e8d27acd14b06004506c43053b199 skills/create-verification-skill/SKILL.md'
pinned "the skill create-verification-skill, README.md" 'blob fb64570cfab3bbe672fe80925651933ebd57aa33 skills/create-verification-skill/references/feature-map-example/README.md'
pinned "the skill create-verification-skill, create-note.md" 'blob 21357566b69223a503d6780a04fb90ce540eae22 skills/create-verification-skill/references/feature-map-example/create-note.md'
pinned "the skill create-verification-skill, search.md" 'blob 1f8e57d3aaf19cf27a9464d55fa72e46bcbc8b0f skills/create-verification-skill/references/feature-map-example/search.md'
pinned "the skill figure-it-out" 'blob 625a53c4d8be54dcca071952859aeaa1e0ccff9c skills/figure-it-out/SKILL.md'
pinned "the skill in-your-own-words" 'blob 4b2a476a9017863032c8dba9d12f0a2026943292 skills/in-your-own-words/SKILL.md'
pinned "the skill interrogate" 'blob 169f5b478f4cb53a4c5ab6046576034b4b07cfe8 skills/interrogate/SKILL.md'
pinned "the skill ketchup" 'blob 9eef27f92f8029137a7bfa7378305b075df9dc4f skills/ketchup/SKILL.md'
pinned "the skill maintain-verification-skill" 'blob a2680b91fead45a0b4963d8c367a854956bea59d skills/maintain-verification-skill/SKILL.md'
pinned "the skill tdd" 'blob ca6f24c963001d9d518db2936dfe3d12f29b4e94 skills/tdd/SKILL.md'
pinned "the skill typescript-best-practices" 'blob e1e5aa7c97ed39c425d60d933a96424a3f14539e skills/typescript-best-practices/SKILL.md'
pinned "the skill typescript-best-practices, patterns.md" 'blob f8dd99b63ecb469a090b8fa0a7e235d3239cb9ec skills/typescript-best-practices/references/patterns.md'
pinned "the skill why" 'blob 99397830ddc11c8d7118272a4a3b2e59c8803891 skills/why/SKILL.md'
for name in arena reflect show-me-your-work technical-writing unslop; do
  check "skills: $name is not copied" "" "$(find "$COPIES" -name "$name")"
done
while IFS='|' read -r name words; do
  line=$(grep -E "^- \`skills/$name/SKILL\.md\`: [A-Za-z]" "$SKILLS" 2>/dev/null)
  check "skills: the index rule has a line for $name" 1 "$(printf '%s' "$line" | grep -c '')"
  check "skills: the index rule says which work $name fits" yes "$(printf '%s' "$line" | grep -qF -e "$words" && echo yes)"
  check "skills: $name is copied" yes "$([ -f "$COPIES/skills/$name/SKILL.md" ] && echo yes)"
  case $name in interrogate|maintain-verification-skill)
    check "skills: the index rule keeps $name to a session" yes "$(printf '%s' "$line" | grep -qF 'In a session only.' && echo yes)" ;;
  esac
done <<'EOF'
architect|two sketches
figure-it-out|fits no playbook
why|from the commits
tdd|failing test first
blast-radius|outside its diff
interrogate|stress-test
in-your-own-words|Restate what Max wants
ketchup|what waits on him
bro|plain words
correct|corrected twice
create-verification-skill|drive it as a user does
maintain-verification-skill|audit
typescript-best-practices|Reading or editing
EOF
check "skills: the index rule has a line for these skills and no other" 13 "$(sed -n '/^## Index$/,$p' "$SKILLS" 2>/dev/null | grep -c '^-')"
for file in skills/typescript-best-practices/references/patterns.md docs/harness/claude-code.md; do
  check "skills: $file is copied" yes "$([ -f "$COPIES/$file" ] && echo yes)"
done
check "skills: the index rule opens with the path filter of the library, then its heading" "$LIBRARY_FILTER # pstack's skills" "$(opens "$SKILLS")"
check "skills: the index rule holds no marked block" 0 "$(grep -cF 'pstack:begin' "$SKILLS" 2>/dev/null)"
while IFS= read -r words; do holds "skills: the index rule says: $words" "$SKILLS" "$words"; done <<'EOF'
Each skill is one file under `~/Code/kitsune/claude/plugins/kitsune/references/pstack/`
Read it with the Read tool before the work it fits.
The Skill tool does not load it.
`~/Code/kitsune/claude/plugins/kitsune/references/pstack-names.md` says what each such name means here.
Read it with the first skill of a session.
A rule, a repo's `AGENTS.md`, a gate, the steps of a skill of Kitsune's and an agent's own file outrank a pstack skill wherever they differ.
No model of another vendor runs, nobody but Max merges, and a pipeline agent asks nobody.
In your reply, name each skill you read and what it shaped.
EOF
SKILL='pstack/skills/[a-z-]+/SKILL\.md'  # a skill pointer
stray() {  # stray <file>...: the skill pointers in these files that lead to no copy. Files without any pointer are a finding too
  local p all; all=$(grep -ohE "$SKILL" "$@" 2>/dev/null | sort -u); [ -n "$all" ] || echo "no pointer found"
  for p in $all; do [ -f "$PLUGIN/references/$p" ] || echo "$p"; done
}
check "skills: every pointer in Kitsune's own files is copied" "" "$(stray "$NAMES" "$TEMPLATE" "$PLUGIN"/agents/*.md "$PLUGIN"/skills/*/SKILL.md "$REPO"/claude/rules/*.md)"
# shellcheck disable=SC2016 # the engine fills the variable, the files hold its name
check "skills: every pointer in an agent or skill file has the plugin's path in front" \
  "$(grep -ohE "$SKILL" "$PLUGIN"/agents/*.md "$PLUGIN"/skills/*/SKILL.md | grep -c '')" \
  "$(grep -ohE '\$\{CLAUDE_PLUGIN_ROOT\}/references/'"$SKILL" "$PLUGIN"/agents/*.md "$PLUGIN"/skills/*/SKILL.md | grep -c '')"

check "names reference: one row for the eight skills that need no translation" 1 "$(awk -F'|' '
  index($2, "`blast-radius`") && index($2, "`bro`") && index($2, "`correct`") && index($2, "`create-verification-skill`") &&
  index($2, "`in-your-own-words`") && index($2, "`ketchup`") && index($2, "`maintain-verification-skill`") &&
  index($2, "`typescript-best-practices`")' "$NAMES" 2>/dev/null | grep -c '')"
while IFS= read -r words; do holds "names reference: it says: $words" "$NAMES" "$words"; done <<'EOF'
# What the names in pstack's playbooks and skills mean here
pstack's skills are byte copies too, in `pstack/skills/<name>/` next to this file.
Their index is the rule `~/.claude/rules/pstack-skills.md`.
What this file says of a playbook holds for a copied skill as well.
- Each of these holds for a copied skill as it holds for a playbook.
- No model of another vendor runs. Where a copy asks for more than one model, the models are Claude's, named by alias.
A name with no row is looked up on upstream's page for Claude Code
A name that is in neither is skipped: go on with the playbook or the skill, and say in one line of your reply which name you skipped.
`pstack/docs/harness/claude-code.md` next to this file is upstream's own page
For a name in a playbook or a skill, the table above holds first.
- Its `<pstack>` folder is `pstack/` next to this file. That folder holds only what its `manifest.txt` names, so a skill file that is not there was not taken.
- `/pstack:<name>` is no command here. A skill is read as a file, and Max is never told to type one.
- `TodoWrite` is the session's task list. A pipeline agent keeps the list in its report.
- `pstack:poteto-agent` and `pstack:comment-sicko` do not exist here. A session uses a general-purpose subagent in their place, and a pipeline run skips the step.
- `pstack-models.md` and `setup-pstack` are not used. `model-routing.md` next to this file and the agent files name the models.
- `gh pr create` gives way to the `pr` skill in a session and to the shipper in a pipeline run.
- There is no Bugbot here. A step that needs it is skipped.
EOF
check "names reference: it spells no full model id" "" "$(grep -oE 'claude-[a-z]+-[0-9]|gemini-|gpt-[0-9]' "$NAMES" 2>&1)"

while IFS='|' read -r file pointer words; do wired "$file" "$pointer" "$words"; done <<'EOF'
agents/verifier.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/blast-radius/SKILL.md|take its steps 1 to 5 for the diff
agents/verifier.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/blast-radius/SKILL.md|find the one fact the change is safe because of
agents/verifier.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/blast-radius/SKILL.md|prove it with one script that runs the real code
agents/verifier.md|Write that script|in the scratchpad directory your environment names
agents/verifier.md|Write that script|never in the repo
agents/verifier.md|Write that script|paste its text and its output into the report
agents/verifier.md|Give the proof about ten minutes|a fact you have not proven by then is `unproven`
agents/verifier.md|A fact the run disproves|goes under `Blocking`
agents/verifier.md|A fact the run disproves|an unproven one under `Gaps`
agents/verifier.md|Blast radius: <|the step of the skill's scale it reached
agents/verifier.md|Blast radius: <|and the script with its output, or unproven and why
agents/verifier.md|Skip steps 3 and 4|Its `Blast radius:` line reads `not run, fix check`.
agents/verifier.md|are the only places you write|That folder, `rulings.md` and the script of step 4
agents/verifier.md|When the repo has a verification skill|read it first
agents/verifier.md|When the repo has a verification skill|its launch, drive, evidence and cleanup steps stand for the generic tools named below
agents/verifier.md|When the repo has a verification skill|The evidence still goes to the folder this step names.
agents/verifier.md|A step of that skill that fails because of the diff|is an item under `Blocking`, with the step and its output
agents/verifier.md|A step of that skill that fails because of the diff|the app no longer does what the feature file says
agents/verifier.md|A step of that skill that fails because of the diff|the diff changed that behaviour and left the feature file as it was
agents/verifier.md|A step of that skill that fails because of the diff|or the diff wrote that step wrong
agents/verifier.md|A step that fails for a reason the diff did not cause|is a line under `Gaps` with the step and its output
agents/verifier.md|When the repo has a verification skill|You fix neither the skill nor the app.
agents/builder.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/create-verification-skill/SKILL.md|For a plan step that creates it, read `${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/create-verification-skill/SKILL.md` in full
agents/builder.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/create-verification-skill/SKILL.md|do its sections 1 to 4, with `.claude/skills/` where it says `.cursor/skills/`
agents/builder.md|Answer its questions from the code|what the code does not answer is a row in `rulings.md`, and you ask nobody
agents/builder.md|Verification skill.|Skip its section 5.
agents/builder.md|Have the skill's evidence step write|to the folder the caller names, and to a new temp folder when the caller names none.
agents/builder.md|Have the skill's evidence step write|The skill never picks a path inside the repo by itself.
agents/builder.md|never touch files outside the repo|but your scratchpad directory, which the proof run of a verification skill writes to.
agents/builder.md|For your own proof run|that folder is the scratchpad directory your environment names, the one place outside the repo you write to for this step
agents/builder.md|Verification skill.|Write the files with the Write and Edit tools only.
agents/builder.md|A write there that is denied is a blocker|go on with the next step that does not depend on it
agents/builder.md|A write there that is denied is a blocker|never write there with a Bash command in its place
agents/builder.md|Verification skill.|Stop every process you started for its proof run, and no other.
agents/builder.md|Verification skill.|name each of pstack's skills you read and the step it shaped, or say that you read none
agents/builder.md|Docs check|the repo's verification skill under `.claude/skills/`, when it has one
agents/builder.md|Report, in this order|the playbooks you read, the skills you read
agents/reviewer.md|pstack's skills, byte copies under|a change that only fails to follow one is no finding, neither blocking nor a nit
agents/reviewer.md|Docs pass|the repo's verification skill under `.claude/skills/` when it has one
references/plan-template.md|pstack/skills/create-verification-skill/SKILL.md|the plan's first task creates it
references/plan-template.md|A verification skill comes first|the repo has no `.claude/skills/verify-<app>/`
references/plan-template.md|A verification skill comes first|in the feature's own pull request
references/plan-template.md|A verification skill comes first|A repo with no app to run gets no such task.
references/plan-template.md|A verification skill comes first|The task ends with the check that git sees the folder, as the paragraph "Verification skill" of the builder's file says (`agents/builder.md`, one folder above this file), also when the session builds the work itself.
skills/feature/SKILL.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/architect/SKILL.md|Where the shape of the change is open (its types, signatures or module boundaries)
skills/feature/SKILL.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/architect/SKILL.md|sketch two shapes
skills/feature/SKILL.md|A shape that is hard to reverse|becomes a question of the round, with both sketches as its options
skills/feature/SKILL.md|Any other shape you pick|the pick is a row in `rulings.md`
skills/feature/SKILL.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/figure-it-out/SKILL.md|When the work fits no playbook of the index
skills/feature/SKILL.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/figure-it-out/SKILL.md|take its phases A and B for the plan's order
skills/feature/SKILL.md|Show what a reviewer needs|the playbooks and the skills that were read
skills/pipeline/SKILL.md|Before you write that message|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/ketchup/SKILL.md
skills/pipeline/SKILL.md|Before you write that message|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/bro/SKILL.md
skills/pipeline/SKILL.md|Before you write that message|${CLAUDE_PLUGIN_ROOT}/references/pstack-names.md
skills/pipeline/SKILL.md|Before you write that message|The second line of the message, right after its first part, is one sentence that names what waits on Max, or says that nothing does.
skills/pipeline/SKILL.md|Before you write that message|Each blocker and each open finding that waits on Max is written as an action item: the call, your pick, what it changes for him, the evidence and the risk.
skills/pipeline/SKILL.md|Before you write that message|Every line you write yourself is in plain words.
skills/pipeline/SKILL.md|Before you write that message|A stage report and a line that is copied as it stands stay as they are.
skills/pipeline/SKILL.md|Before you write that message|The parts above keep their order and their content, and none is cut to save words.
agents/retro.md|description:|opens pull requests for at most three changes, each tied to one piece of it
agents/retro.md|description:|A change is a rule change or, at most once, a check for a rule that was missed again.
agents/retro.md|It opens no rule change.|the one that cost Max the most comments and commits may get one check
agents/retro.md|It opens no rule change.|that check counts among the three
agents/retro.md|Change only those files.|The check below is the one exception.
agents/retro.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/correct/SKILL.md|Before you write it
agents/retro.md|The check. At most one per run|${CLAUDE_PLUGIN_ROOT}/references/pstack-names.md
agents/retro.md|The check. At most one per run|Its step that reads commits and review comments adds no evidence: the list above stays the whole of it.
agents/retro.md|The check. At most one per run|The check is a test, a lint rule or a hook script in this repo, the one the run was in, and never product code.
agents/retro.md|The check. At most one per run|A fix by architecture or by types is a proposal in your report, with the files it would touch, and you build none of it.
agents/retro.md|The check. At most one per run|The mistake needs a pushed commit of the PR that held it and that Max's own commit or a send-back later corrected.
agents/retro.md|The check. At most one per run|A mistake that a fix round removed before the push gets no check, and neither does one that is still in the merge commit: each is a proposal.
agents/retro.md|The check. At most one per run|Build the check in the folder you run in, which is a worktree of your own, on a branch of its own
agents/retro.md|The check. At most one per run|git switch -c chore/retro-<feature>-check origin/<default branch>
agents/retro.md|The check. At most one per run|Never build it in a second worktree, because the review gate counts a review only for the folder it ran in.
agents/retro.md|The check. At most one per run|Prove the check twice and keep both outputs.
agents/retro.md|The check. At most one per run|In a new worktree of the commit that held the mistake (`git worktree add --detach`), with the check's files copied in and what the check needs to run installed, it fails
agents/retro.md|The check. At most one per run|its output names the mistake
agents/retro.md|The check. At most one per run|A failure for any other reason, such as a missing module, proves nothing.
agents/retro.md|The check. At most one per run|In your own folder, which holds the merge, it passes.
agents/retro.md|The check. At most one per run|Then run the repo's test and lint commands from `AGENTS.md`.
agents/retro.md|The check. At most one per run|Then stage the check, run the `code-review` skill on the staged diff and fix what it finds.
agents/retro.md|The check. At most one per run|After an edit made for the review, copy the check's files into that worktree again, run both proofs and those commands again, and stage again.
agents/retro.md|The check. At most one per run|Then commit.
agents/retro.md|The check. At most one per run|When the proofs are done, bring that worktree back to its commit and remove it: `git restore` each file that was there before, delete each new one, and go on until `git status --porcelain` prints nothing there.
agents/retro.md|Take the check out again, on disk and in the index|and write it as a proposal in the report
agents/retro.md|Take the check out again, on disk and in the index|when you cannot show it failing on the mistake
agents/retro.md|Take the check out again, on disk and in the index|when those commands are not green after one repair
agents/retro.md|Take the check out again, on disk and in the index|when a gate asks or denies
agents/retro.md|Take the check out again, on disk and in the index|For a file that was there before, that is `git restore --staged --worktree`.
agents/retro.md|Take the check out again, on disk and in the index|For a new file, it is `git restore --staged` when the file is staged, and then deleting it.
agents/retro.md|The check. At most one per run|Note the commit id that `git rev-parse HEAD` prints now.
agents/retro.md|The check. At most one per run|When the commit was already made, run `git reset --soft <that id>` first, so that no commit holds the check.
agents/retro.md|The check. At most one per run|The check has its own published PR, opened through the `pr` skill like the others
agents/retro.md|Group the rule changes by repo|one branch `chore/retro-<feature>` and one published PR per repo
agents/retro.md|The check. At most one per run|Its commit is `test(<area>): <the mistake it catches>`
agents/retro.md|The check. At most one per run|or `chore(<area>): <the mistake it catches>` for a lint rule or a hook script
agents/retro.md|The check. At most one per run|its body holds the evidence and both outputs of the proof
agents/retro.md|Then whether the run log was there.|Then the check: its PR URL with the two outputs of its proof, or the proposal and why it stayed one, or "no check".
skills/retro/SKILL.md|description:|Use when the Kitsune mod says "Run the kitsune retro for the feature <feature>", after a pipeline's PR was merged, or when Max asks in words for the cleanup and retro of a merged feature, as after the session that ran it closed.
skills/retro/SKILL.md|description:|Spawns the retro agent, which proposes at most three changes tied to evidence from the run, rule changes and at most one check.
skills/retro/SKILL.md|description:|Not for a run that is not merged.
skills/retro/SKILL.md|Spawn `kitsune:retro` with the Agent tool|and `isolation: worktree` on the call, which gives the agent a folder of its own
skills/retro/SKILL.md|Pass on its report in one message|Then the check: its PR with the two outputs of its proof, or the proposal, or that there is none.
skills/retro/SKILL.md|Pass on its report in one message|shows a worktree on the branch `chore/retro-<feature>-check`
skills/retro/SKILL.md|Pass on its report in one message|remove it with `git worktree remove <path>`, never with `--force`, and say so when that fails
agents/verifier.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/blast-radius/SKILL.md|`${CLAUDE_PLUGIN_ROOT}/references/pstack-names.md` says what the names in it mean here
agents/verifier.md|When nothing in the diff runs|because it changes only text such as docs, rules or agent files
agents/verifier.md|When nothing in the diff runs|the `Blast radius:` line reads `not applicable` with that reason, and nothing goes under `Gaps`
agents/verifier.md|Blast radius: <|the one fact
agents/verifier.md|Blast radius: <|or not applicable and why
agents/verifier.md|Boot and smoke.|When the repo has a verification skill
agents/verifier.md|When the repo has a verification skill|its launch command for the one `AGENTS.md` names, also when `AGENTS.md` names none
agents/builder.md|After the first file is written|run `git check-ignore -q .claude/skills/verify-<app>/SKILL.md`
agents/builder.md|If that is the repo's own `.gitignore`|add the lines `!.claude/skills/`, `.claude/skills/*` and `!.claude/skills/verify-*/` at its end, in this order
agents/builder.md|A rule in any other file|A rule in any other file is a blocker.
agents/builder.md|A rule in any other file|So is an exit 0 after the lines were added, and then you take the three lines out again.
agents/builder.md|After the last file is written|run `git status --porcelain --ignored --untracked-files=all .claude/skills/verify-<app>/`
agents/builder.md|After the last file is written|A line that starts with `!!` names a file another ignore rule still hides
agents/builder.md|After the last file is written|rename it or move it inside the skill's folder until no such line is left
agents/builder.md|Verification skill.|Call a helper script of the skill with `bash <script>`
agents/builder.md|Verification skill.|Never add the files with `git add -f`.
references/plan-template.md|A verification skill comes first|When the spec's Acceptance names a state to look at in the running app
skills/feature/SKILL.md|${CLAUDE_PLUGIN_ROOT}/references/pstack/skills/architect/SKILL.md|in the session and not in a file
EOF
for file in agents/retro.md skills/retro/SKILL.md; do  # a strict reader of the frontmatter takes ": " as a second key
  check "wiring: the description of $file is one plain value" plain "$(sed -n 's/^description: //p' "$PLUGIN/$file" | awk '{ print (/: /) ? "a colon and a space" : "plain" }')"
done

while IFS='|' read -r file words; do holds "kept: $file says: $words" "$REPO/$file" "$words"; done <<'EOF'
claude/rules/typescript.md|read `~/Code/kitsune/claude/plugins/kitsune/references/pstack/skills/typescript-best-practices/SKILL.md`
claude/rules/typescript.md|Before the first edit of a TypeScript file, in a session and in a pipeline run alike, read
claude/rules/typescript.md|and `references/patterns.md` in its folder for the examples
claude/rules/typescript.md|The bullets above, the project's lint and its `AGENTS.md` outrank it.
claude/rules/docs.md|skills/verify-<app>/
claude/CLAUDE.md|.claude/skills/verify-<app>/
EOF
check "kept: the TypeScript rule opens with its path filter" "--- paths:" "$(head -2 "$REPO/claude/rules/typescript.md" | paste -sd ' ' -)"
IGNORE="$REPO/bootstrap/git/gitignore"
while IFS= read -r line; do check "kept: the ignore template has the line $line" 1 "$(grep -cxF -e "$line" "$IGNORE")"; done <<'EOF'
!.claude/skills/
.claude/skills/*
!.claude/skills/verify-*/
EOF
git init -q "$T/ignore"; cp "$IGNORE" "$T/ignore/.gitignore"
while read -r want path; do  # git check-ignore exits 1 for a path git sees, 0 for one it ignores
  mkdir -p "$T/ignore/$(dirname "$path")"; echo x > "$T/ignore/$path"
  git -C "$T/ignore" check-ignore -q "$path"; check "kept: the ignore template on $path" "$want" "$?"
done <<'EOF'
1 .claude/skills/verify-app/SKILL.md
1 .claude/skills/verify-app/features/README.md
0 .claude/skills/other/SKILL.md
0 .claude/settings.local.json
1 .claude/settings.json
0 .claude/agents/a.md
0 .claude/CLAUDE.md
EOF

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
for args in "" "fetch" "copy" "copy a b c"; do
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
