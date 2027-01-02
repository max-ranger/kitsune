#!/bin/bash
# Tests scripts/instruction-load.sh against a throwaway folder, and the budget on the checkout's own files.
#   bash claude/plugins/kitsune/tests/instruction-load.test.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/../scripts/instruction-load.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-load.XXXXXX")
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
check() {  # check <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}

# A folder with a guide of three words, a rule of four without a header, a rule of two with a paths
# header, and a rule of five whose header names no paths, which loads in every session like the first.
D="$T/claude"; mkdir -p "$D/rules"
printf 'one two three\n' > "$D/CLAUDE.md"
printf 'four words are here\n' > "$D/rules/always.md"
printf -- '---\npaths:\n  - "**/*.sh"\n---\n\nonly two\n' > "$D/rules/scoped.md"
printf -- '---\ntitle: x\n---\n\nfive\n' > "$D/rules/other-header.md"
printf 'not a rule\n' > "$D/rules/notes.txt"
OUT=$(bash "$SCRIPT" "$D" 2>"$T/err"); RC=$?
check "a count exits 0" 0 "$RC"
check "the last line sums each kind, a header not counted" "Always on: 12 words in 3 files. With matching files: 2 words in 1 files." "$(printf '%s\n' "$OUT" | tail -1)"
check "a rule with a paths header loads with files" "with files     2  rules/scoped.md" "$(printf '%s\n' "$OUT" | grep 'scoped.md')"
check "a rule whose header names no paths is always on, header counted" "always on      5  rules/other-header.md" "$(printf '%s\n' "$OUT" | grep 'other-header.md')"
check "a file that is no .md rule is left out" 0 "$(printf '%s\n' "$OUT" | grep -c 'notes.txt')"
check "the largest always-on file comes first" "always on      5  rules/other-header.md" "$(printf '%s\n' "$OUT" | head -1)"

bash "$SCRIPT" --check 12 "$D" >/dev/null 2>"$T/err"
check "a load at the budget passes" 0 "$?"
bash "$SCRIPT" --check 11 "$D" >/dev/null 2>"$T/err"
check "a load over the budget exits 1" 1 "$?"
check "and says the two numbers and what to do" 1 "$(grep -c 'hold 12 words, over the budget of 11. Give the new text a paths: header' "$T/err")"

# A file name is text from outside: a control character in it is shown escaped, on its own line.
printf 'x\n' > "$D/rules/$(printf 'bad\rname').md"
OUT=$(bash "$SCRIPT" "$D" 2>/dev/null)
check "a carriage return in a file name is shown escaped" 1 "$(printf '%s\n' "$OUT" | grep -c 'rules/bad\\x0dname.md')"
check "and draws no line of its own" 0 "$(printf '%s' "$OUT" | tr -cd '\r' | wc -c | tr -d ' ')"

bash "$SCRIPT" "$T/nowhere" >/dev/null 2>"$T/err"
check "a folder without a CLAUDE.md exits 2" 2 "$?"
check "and says so" "instruction-load: the folder holds no CLAUDE.md" "$(cat "$T/err")"
bash "$SCRIPT" --check many "$D" >/dev/null 2>"$T/err"
check "a budget that is no number exits 2" 2 "$?"

check "run from its own folder, it still finds the checkout's files" "$(bash "$SCRIPT" 2>/dev/null | tail -1)" "$(cd "$HERE/../scripts" && bash instruction-load.sh 2>/dev/null | tail -1)"
check "and that line is a count" 1 "$(bash "$SCRIPT" 2>/dev/null | tail -1 | grep -c '^Always on: [0-9]* words in 7 files')"

# The checkout's own files: the five rules that load with files carry their header, and the rest fits the budget.
OWN=$(bash "$SCRIPT" 2>/dev/null)
for rule in testing docs principles pstack-playbooks pstack-skills; do
  check "the checkout: $rule.md loads with files" 1 "$(printf '%s\n' "$OWN" | grep -c "^with files .* rules/$rule.md\$")"
done
for rule in git simplicity brain evidence writing output; do
  check "the checkout: $rule.md is always on" 1 "$(printf '%s\n' "$OWN" | grep -c "^always on .* rules/$rule.md\$")"
done

# The installer's config step, in a throwaway home: an old copy of a rule that had no header is replaced
# by the checkout's, and the step then says what the live copies load in every session.
ROOT="$(cd "$HERE/../../../.." && pwd)"
H="$T/home"; mkdir -p "$H/.claude/rules"
printf '# Tests worth keeping\n\nan old copy without a header\n' > "$H/.claude/rules/testing.md"
INST=$(HOME="$H" GIT_CONFIG_GLOBAL=/dev/null bash "$ROOT/bootstrap/install.sh" --only claude-config 2>&1); IRC=$?
check "the installer's config step exits 0" 0 "$IRC"
check "the old copy of a rule is replaced by the checkout's" "" "$(diff "$ROOT/claude/rules/testing.md" "$H/.claude/rules/testing.md" 2>&1)"
check "the step ends with the count of what the live copies load" "== claude-config: $(bash "$SCRIPT" 2>/dev/null | tail -1)" "$(printf '%s\n' "$INST" | tail -1)"
DRY=$(HOME="$T/empty-home" GIT_CONFIG_GLOBAL=/dev/null bash "$ROOT/bootstrap/install.sh" --dry-run --only claude-config 2>&1)
check "a dry run on a home without a guide prints no count" 0 "$(printf '%s\n' "$DRY" | grep -c 'Always on')"
check "and writes nothing" no "$([ -e "$T/empty-home/.claude" ] && echo yes || echo no)"

echo "instruction-load: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
