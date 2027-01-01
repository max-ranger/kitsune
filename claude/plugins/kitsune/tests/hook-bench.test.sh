#!/bin/bash
# The hook benchmark, one run per hook: it times every hook the wiring holds an ordinary call
# with and no other, and leaves nothing behind. The figures themselves are the machine's.
#   bash claude/plugins/kitsune/tests/hook-bench.test.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
T=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-hook-bench-test.XXXXXX")
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()  { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n      got: %s\n' "$1" "$2"; }

mkdir "$T/home" "$T/tmp"
# The benchmark points the hooks at a state folder of its own. This one only keeps a slip away from the user's.
export KITSUNE_STATE="$T/state"
OUT=$(HOME="$T/home" TMPDIR="$T/tmp" bash "$ROOT/scripts/hook-bench.sh" -n 1 2>&1); RC=$?
[ "$RC" = 0 ] && ok || bad "exit code of a run" "$RC: $OUT"
# part <label> <text>: the lines of one call, from its label to the blank line after it
part() { printf '%s\n' "$OUT" | awk -v label="$1" '$0 == label {on = 1} on && $0 == "" {exit} on'; }
has()   { case $(part "$1") in *"$2"*) ok ;; *) bad "$1 holds $2" "$(part "$1")" ;; esac; }
lacks() { case $(part "$1") in *"$2"*) bad "$1 holds no $2" "$(part "$1")" ;; *) ok ;; esac; }

# Every hook the wiring starts for a Bash call and holds it with, by the name of its script.
for script in $(jq -r '.hooks | (.PreToolUse, .PostToolUse)[] | select(.matcher == "" or .matcher == "Bash") | .hooks[] | select(.async != true) | .command | sub(".*/scripts/"; "") | sub(" .*"; "")' "$ROOT/hooks/hooks.json" | sort -u); do
  has 'Bash: ls -la' "    $script"
done
# timed <label> <event>: the event's hooks were also timed all at once
timed() { case $(part "$1") in *"  $2, all "[0-9]*" at once: median "[0-9]*" ms, 19 in 20 within "[0-9]*" ms"*) ok ;; *) bad "$1 times the $2 hooks at once" "$(part "$1")" ;; esac; }
timed 'Bash: ls -la' PreToolUse; timed 'Bash: ls -la' PostToolUse
has 'Edit: src/app.ts' '    design-pretrigger.sh'
has 'Edit: src/app.ts' '    track-edits.sh'
# A hook marked async holds no call, and a Bash hook is none of an Edit's or a Read's.
lacks 'Edit: src/app.ts' 'format-on-save.sh'
lacks 'Edit: src/app.ts' 'security-gate.sh'
lacks 'Read: src/app.ts' 'security-gate.sh'
timed 'Read: src/app.ts' PreToolUse
has 'Read: src/app.ts' '    loop-guard.sh check'
case $(part 'Read: src/app.ts') in *'held for about '[0-9]*' ms by hooks'*) ok ;; *) bad "the sum of a call is a number" "$(part 'Read: src/app.ts')" ;; esac

# Nothing stays: no run record in the user's state folder, no throwaway repo.
[ -e "$T/home/.claude" ] && bad "the run wrote under HOME" "$(find "$T/home" | head -5)" || ok
[ -e "$T/state" ] && bad "the run wrote into the caller's state folder" "$(find "$T/state" | head -5)" || ok
[ -z "$(ls -A "$T/tmp")" ] && ok || bad "the run left its folder" "$(ls -A "$T/tmp")"

bash "$ROOT/scripts/hook-bench.sh" -n 0 >/dev/null 2>&1; [ $? = 2 ] && ok || bad "exit code for no runs" "not 2"
bash "$ROOT/scripts/hook-bench.sh" -n >/dev/null 2>&1; [ $? = 2 ] && ok || bad "exit code for -n without a number" "not 2"

echo "hook-bench: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
