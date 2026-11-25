#!/bin/bash
# The router eval, run by hand: every fixture prompt goes through the router the way the
# prompt hook runs it (brain_route: Haiku, router.md, the committed catalogue), and the
# pick is compared with the skill the fixture expects. It measures the router instead of
# judging it by feel. Not part of test.sh: it calls the model once per fixture, on the
# session's login.
#   bash claude/plugins/kitsune/scripts/router-eval.sh [fixtures.tsv]
# A fixture line is `<expected><tab><prompt>`. Expected is a catalogue name, `none`, or
# several names joined with `|` when more than one skill is a right answer. Empty lines and
# lines that start with # are skipped. The hook only routes prompts of twelve words or more,
# so shorter fixtures say nothing about a session.
# Each call gets 20 seconds (KITSUNE_ROUTER_EVAL_BOUND, whole seconds), not the hook's six,
# so the numbers say what the model picks. Calls over six seconds are counted: the hook
# would have cut them. A call the model did not answer (not reached, an error, the bound) is
# an `error` line and stays out of the score, so a broken setup cannot look like a result.
# Prints one line per fixture and the totals. Exits 1 when the fixture file is missing or
# holds no fixture line, or when no call was answered, else 0: the numbers are the result.
source "$(dirname "$0")/_brain.sh"
FIX=${1:-$BRAIN_SCRIPTS/../tests/fixtures/router-eval.tsv}
if [ ! -f "$FIX" ]; then echo "router-eval: no fixture file at $FIX" >&2; exit 1; fi
BOUND=${KITSUNE_ROUTER_EVAL_BOUND:-20}
case $BOUND in ''|*[!0-9]*|0) BOUND=20 ;; esac
now_ms() { perl -MTime::HiRes=time -e 'printf "%d\n", time * 1000'; }

N=0; RIGHT=0; FALSE_PICK=0; MISS=0; WRONG=0; SLOW=0; ERRORS=0
while IFS=$'\t' read -r WANT PROMPT || [ -n "$WANT" ]; do
  case $WANT in ''|'#'*) continue ;; esac
  [ -n "$PROMPT" ] || continue
  N=$((N + 1))
  T0=$(now_ms)
  OUT=$(brain_route "$PROMPT" "$BOUND"); RC=$?
  MS=$(($(now_ms) - T0))
  GOT=${OUT%%$'\t'*}
  GOT=${GOT:-none}
  if [ "$RC" -ne 0 ]; then
    VERDICT=error; GOT="no answer"; ERRORS=$((ERRORS + 1))
  else
    [ "$MS" -gt 6000 ] && SLOW=$((SLOW + 1))
    if printf '%s\n' "$WANT" | tr '|' '\n' | grep -qxF -- "$GOT"; then
      VERDICT=right; RIGHT=$((RIGHT + 1))
    elif [ "$WANT" = none ]; then
      VERDICT="false pick"; FALSE_PICK=$((FALSE_PICK + 1))
    elif [ "$GOT" = none ]; then
      VERDICT=miss; MISS=$((MISS + 1))
    else
      VERDICT=wrong; WRONG=$((WRONG + 1))
    fi
  fi
  printf '%-10s  want %-48s got %-48s %6d ms  %s\n' "$VERDICT" "$WANT" "$GOT" "$MS" "${PROMPT:0:60}"
done < "$FIX"

if [ "$N" -eq 0 ]; then echo "router-eval: no fixture line in $FIX (a line is <expected><tab><prompt>)" >&2; exit 1; fi
printf '\n%d of %d right. False picks (a skill where none was expected): %d. Misses (none where a skill was expected): %d. Wrong skill: %d. Slower than the six seconds of the hook: %d. No answer from the model: %d.\n' \
  "$RIGHT" "$((N - ERRORS))" "$FALSE_PICK" "$MISS" "$WRONG" "$SLOW" "$ERRORS"
[ "$ERRORS" -eq "$N" ] && exit 1
exit 0
