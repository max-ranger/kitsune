#!/bin/bash
# SessionStart: say where knowledge lives (the brain) and what the repo keeps in git (AGENTS.md
# with the load and the review policy, the specs). A repo that still has docs/overview.md or
# docs/review.md is asked to fold them into AGENTS.md. A repo where the kitsune git hooks are not
# in effect is named. The brain's own content arrives through the brain brief (brain-brief.sh).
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

jq -nc --arg m "$MSG" '{continue:true,suppressOutput:true,hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}'
