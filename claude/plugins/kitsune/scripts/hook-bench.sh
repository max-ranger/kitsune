#!/bin/bash
# Times the hooks that hold an ordinary tool call: for each of a few everyday calls, every hook
# hooks.json wires to its PreToolUse and PostToolUse, each alone and all of one event at once,
# which is how the engine starts them. By hand, not in a session: nothing here runs on a tool call.
#   bash scripts/hook-bench.sh [-n <runs per hook, default 15>]
# The calls go to a throwaway repo and state folder with synthetic input. HOME stays, so a hook
# takes the path it takes in a session on this machine. Left out: hooks marked async, which hold
# no call, the hooks of other events, and the calls that build or test on purpose (git commit).
# A figure is this machine's at this load: compare two runs made one after the other.
set -u
RUNS=15
[ "${1:-}" = -n ] && { RUNS=${2:-}; shift 2; }
case $RUNS in ''|*[!0-9]*|0) echo "usage: hook-bench.sh [-n <runs per hook>]" >&2; exit 2 ;; esac
for program in git jq perl; do command -v "$program" >/dev/null 2>&1 || { echo "hook-bench: $program is not installed" >&2; exit 2; }; done
ROOT=$(cd "${BASH_SOURCE[0]%/*}/.." && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-hook-bench.XXXXXX")
trap 'rm -rf "$T"' EXIT
W="$T/repo"
git init -q "$W" && mkdir "$W/src" && echo '{"scripts":{"test":"true"}}' > "$W/package.json" && echo 'export const a = 1' > "$W/src/app.ts" \
  || { echo "hook-bench: cannot make the throwaway repo" >&2; exit 1; }
export CLAUDE_PLUGIN_ROOT="$ROOT" KITSUNE_STATE="$T/state"

# Runs each command $RUNS times alone, then all of them at once $RUNS times. One line each:
# <median ms> <95th percentile ms> <command>, the last line for all at once.
read -r -d '' TIMER <<'PERL'
use strict; use Time::HiRes qw(time);
my ($runs, $input, @commands) = @ARGV;
sub once { my $start = time; my @pids;
  for my $c (@_) { my $pid = fork; die "fork: $!" unless defined $pid;
    if (!$pid) { open STDIN, '<', $input or exit 126; exec 'sh', '-c', "$c > /dev/null 2>&1" or exit 127 } push @pids, $pid }
  waitpid $_, 0 for @pids; (time - $start) * 1000 }
sub line { my ($name, @ms) = @_; @ms = sort { $a <=> $b } @ms;
  my $p95 = int(@ms * 0.95); $p95 = $#ms if $p95 > $#ms;
  printf "%d\t%d\t%s\n", $ms[int(@ms / 2)] + 0.5, $ms[$p95] + 0.5, $name }
for my $c (@commands) { line($c, map { once($c) } 1 .. $runs) }
line('', map { once(@commands) } 1 .. $runs);
PERL

rc=0
# bench <label> <tool> <tool_input as JSON>
bench() {
  local label=$1 tool=$2 input=$3 event commands=() command total=0 median p95 name lines
  printf '%s\n' "$label"
  for event in PreToolUse PostToolUse; do
    commands=()
    while IFS= read -r command; do [ -n "$command" ] && commands+=("$command"); done < <(jq -r --arg event "$event" --arg tool "$tool" \
      '.hooks[$event][]? | select(.matcher as $m | $m == "" or ($tool | test("^(" + $m + ")$"))) | .hooks[] | select(.async != true) | .command' "$ROOT/hooks/hooks.json")
    [ ${#commands[@]} -gt 0 ] || { printf '  %s: no hook\n' "$event"; continue; }
    jq -nc --arg event "$event" --arg tool "$tool" --arg cwd "$W" --argjson input "$input" \
      '{session_id: "hook-bench", cwd: $cwd, hook_event_name: $event, tool_name: $tool, tool_input: $input, tool_use_id: "hook-bench"}
       + (if $event == "PostToolUse" then {tool_response: {stdout: "", stderr: ""}} else {} end)' > "$T/input.json"
    lines=$(cd "$W" && perl -e "$TIMER" "$RUNS" "$T/input.json" "${commands[@]}") || { printf '  %s: the timer failed\n' "$event"; rc=1; continue; }
    while IFS=$'\t' read -r median p95 name; do
      if [ -z "$name" ]; then
        printf '  %s, all %s at once: median %s ms, 19 in 20 within %s ms\n' "$event" "${#commands[@]}" "$median" "$p95"
        total=$((total + median))
      else
        name=${name##*/scripts/}
        printf '    %-28s median %4s ms, 19 in 20 within %4s ms\n' "$name" "$median" "$p95"
      fi
    done <<< "$lines"
  done
  printf '  held for about %s ms by hooks, the two medians added\n\n' "$total"
}

printf 'Hook time on an ordinary tool call, %s runs each, from %s\n\n' "$RUNS" "$ROOT/hooks/hooks.json"
bench 'Bash: ls -la' Bash '{"command":"ls -la","description":"List files"}'
bench 'Bash: git status --short' Bash '{"command":"git status --short","description":"Show status"}'
bench 'Edit: src/app.ts' Edit "$(jq -nc --arg f "$W/src/app.ts" '{file_path: $f, old_string: "1", new_string: "2"}')"
bench 'Read: src/app.ts' Read "$(jq -nc --arg f "$W/src/app.ts" '{file_path: $f}')"
exit $rc
