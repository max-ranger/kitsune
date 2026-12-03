#!/bin/bash
# SessionStart: say where knowledge lives (the brain) and what the repo keeps in git (AGENTS.md
# with the load and the review policy, the specs). A repo that still has docs/overview.md or
# docs/review.md is asked to fold them into AGENTS.md. A repo where the kitsune git hooks are not
# in effect is named. The brain's own content arrives through the brain brief (brain-brief.sh).
source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
INPUT=$(cat)
source "$(dirname "$0")/_markers.sh"
mk_init "$INPUT"

ROOT=$(git -C "$MK_CWD" rev-parse --show-toplevel 2>/dev/null)
[ -z "$ROOT" ] && ROOT="$MK_CWD"
MSG="📁 Knowledge lives in the brain: the project note comes with the session brief, more with bm tool search, and new facts go there through bm tool write and bm tool edit, never into docs/. "

if [ ! -f "$ROOT/AGENTS.md" ]; then
  MSG+="This repo has no AGENTS.md yet. Before the first change, copy AGENTS.md, CLAUDE.md and docs/specs/_template/ from kitsune/claude/repo-template and fill the placeholders."
elif grep -q '^## Review' "$ROOT/AGENTS.md"; then
  MSG+="The repo keeps AGENTS.md (what it is, the load, the commands, the review policy under ## Review) and docs/specs/<feature>/{intent,spec,plan,rulings}.md. Feature-sized work starts with /kitsune:feature (one conversation, one approval); fixes and chores need no artifacts."
else
  MSG+="AGENTS.md has no Review section yet. With the next change here, fold docs/review.md into a ## Review section and the Load line of docs/overview.md into ## Project, as in kitsune/claude/repo-template/AGENTS.md, then delete the two files."
fi

# A repo where the kitsune git hooks are not in effect gets the same sentence the git-hooks gate asks with.
source "$(dirname "$0")/_git-hooks.sh"
# Outside a repo there is nothing to say (the gate judges a repo the command creates, this does not).
GH=ok
git -C "$MK_CWD" rev-parse --git-dir >/dev/null 2>&1 && GH=$(gh_state -C "$MK_CWD")
[ "$GH" = ok ] || MSG+=" $(gh_reason "$GH" "$ROOT" -C "$MK_CWD")"

# A muted hook event. This start is appended to the state folder's `starts` with one append
# write, and the file is cut to its newest 200 lines only once it passes 400. A start appended
# by another session between the read and the rename of a cut is lost (rulings). Every
# SessionStart event counts: a start, a resume, a clear or a compaction. The first start ever
# counted is kept in `first-start`, written once (an empty or non-numeric file, left by a hook
# killed mid-write, counts as missing and is seeded again). Per judged event, the scripts wired to it and to no other (this one left out) speak for
# it: muted when their newest run record (_ran.sh), or the first start ever when none has one,
# is over 7 days old and 5 counted starts are newer. Any failure on the way (no wiring, no
# state folder) adds nothing. A hook entry without a string command (a prompt entry) is skipped.
# A nested model call (KITSUNE_INNER set, as _brain.sh tests it) counts no start and adds no warning.
# A `starts` or `first-start` that exists and is not a plain file (a named pipe, a symbolic link,
# a folder) adds nothing. Every open goes through $op: O_NOFOLLOW refuses a link and O_NONBLOCK
# keeps the open of a pipe from waiting, and the -f test on the opened handle carries the
# guarantee that only a plain file is read or written. The -l and -e tests before it only spare
# the open and keep a bad first-start from being removed.
HJ=${KITSUNE_HOOKS_JSON:-$(dirname "$0")/../hooks/hooks.json}
MUTED=$([ -n "${KITSUNE_INNER:-}" ] || jq -r '[.hooks | to_entries[] | .key as $e | .value[]? | .hooks[]? | .command | strings
    | select(test("/scripts/[^ \"]+\\.sh")) | {e: $e, s: capture("/scripts/(?<s>[^ \"]+\\.sh)").s}]
  | unique | group_by(.s) | map(select(length == 1) | .[0] | select(.s != "project-context.sh"))
  | .[] | "\(.e)\t\(.s)"' "$HJ" 2>/dev/null | tr -d '\r' | perl -e '
  use Fcntl;
  my $dir = shift; my $now = time; my (%has, %last);
  exit unless length $dir;
  my $bad = sub { my $p = shift; return lstat($p) && (-l _ || !-f _) };
  my $op = sub { my ($p, $fl) = @_; return undef if $bad->($p);
    sysopen(my $fh, $p, $fl | O_NOFOLLOW | O_NONBLOCK) or return undef;
    return -f $fh ? $fh : undef };
  my $ap = $op->("$dir/starts", O_WRONLY | O_APPEND | O_CREAT) or exit;
  syswrite($ap, "$now\n"); close $ap;
  my @st;
  if (my $in = $op->("$dir/starts", O_RDONLY)) { @st = grep { /^\d+$/ } map { s/\s+$//r } <$in> }
  exit unless @st;
  exit if $bad->("$dir/first-start");
  my $rd = sub { my $fh = $op->("$dir/first-start", O_RDONLY) or return undef; my $l = <$fh>; return (defined $l && $l =~ /^(\d+)\s*$/) ? $1 : undef };
  my $first = $rd->();
  if (!defined $first) {
    unlink "$dir/first-start";
    if (my $fs = $op->("$dir/first-start", O_WRONLY | O_CREAT | O_EXCL)) { syswrite($fs, "$st[0]\n"); close $fs }
    $first = $rd->();
  }
  $first = $st[0] unless defined $first;
  if (@st > 400) {
    @st = @st[-200 .. -1];
    if (my $out = $op->("$dir/starts.$$", O_WRONLY | O_CREAT | O_TRUNC)) { print $out map { "$_\n" } @st; close($out) and rename("$dir/starts.$$", "$dir/starts") }
  }
  while (<STDIN>) {
    chomp; my ($e, $s) = split /\t/; next unless defined $s; $has{$e} = 1;
    my $m = (stat "$dir/ran/$s")[9];
    $last{$e} = $m if defined $m && (!defined $last{$e} || $m > $last{$e});
  }
  for my $e (qw(SessionStart UserPromptSubmit PreToolUse Stop)) {
    next unless $has{$e};
    my $t = $last{$e}; my $day = "";
    if (defined $t) { my @l = localtime $t; $day = sprintf "%04d-%02d-%02d", $l[5] + 1900, $l[4] + 1, $l[3] }
    else { $t = $first }
    next unless $now - $t > 7 * 86400;
    my $n = grep { $_ > $t } @st;
    print "$e|$day|$n\n" if $n >= 5;
  }' "$KITSUNE_STATE_DIR" 2>/dev/null)
while IFS="|" read -r EV DAY N; do
  [ -n "$EV" ] || continue
  if [ -n "$DAY" ]; then SINCE="has run since $DAY"; else SINCE="has ever left a run record"; fi
  NAME="$EV"; [ "$EV" = SessionStart ] && NAME="other SessionStart"
  MSG+=" ⚠️ No $NAME hook of kitsune $SINCE ($N session starts, resumes or compactions since): the hooks of this event may be off. Check claude plugin list and hooks/hooks.json."
done <<< "$MUTED"

jq -nc --arg m "$MSG" '{continue:true,suppressOutput:true,hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}'
