#!/bin/bash
# SessionStart: say where knowledge lives (the brain) and what the repo keeps in git (the pointer
# docs/overview.md, the specs, the review policy). The brain's own content arrives through the
# brain brief (brain-brief.sh).
INPUT=$(cat)
source "$(dirname "$0")/_markers.sh"
mk_init "$INPUT"

ROOT=$(git -C "$MK_CWD" rev-parse --show-toplevel 2>/dev/null)
[ -z "$ROOT" ] && ROOT="$MK_CWD"
MSG="📁 Knowledge lives in the brain: the project note comes with the session brief, more with bm tool search, and new facts go there through bm tool write and bm tool edit, never into docs/. "

if [ -f "$ROOT/docs/overview.md" ]; then
  MSG+="The repo keeps docs/overview.md (a pointer), docs/specs/<feature>/{intent,spec,plan,rulings}.md and docs/review.md (the review policy). Feature-sized work starts with /kitsune:feature (one conversation, one approval); fixes and chores need no artifacts."
else
  MSG+="This repo has no docs/overview.md yet. Before the first feature-sized change, copy what is missing of docs/overview.md (the pointer), docs/review.md and docs/specs/_template/ from kitsune/claude/repo-template/docs."
fi

jq -nc --arg m "$MSG" '{continue:true,suppressOutput:true,hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}'
