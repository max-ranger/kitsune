#!/bin/bash
# SessionStart: point the session at the repo's own docs (the solo-dev SDLC layout).
# Cross-repo knowledge arrives through the brain brief (brain-brief.sh).
INPUT=$(cat)
source "$(dirname "$0")/_markers.sh"
mk_init "$INPUT"

ROOT=$(git -C "$MK_CWD" rev-parse --show-toplevel 2>/dev/null)
[ -z "$ROOT" ] && ROOT="$MK_CWD"
MSG=""

if [ -f "$ROOT/docs/overview.md" ]; then
  MSG="📁 Project docs live in the repo: read docs/overview.md first. Specs: docs/specs/<feature>/{intent,spec,plan,rulings}.md · Decisions (ADRs): docs/decisions/ · Review policy: docs/review.md · Plans from plan mode: docs/plans/. Feature-sized work starts with /kitsune:feature (one conversation, one approval); fixes and chores need no artifacts."
else
  MSG="📁 This repo has no docs/ yet. Before the first feature-sized change, scaffold it from kitsune/claude/repo-template/docs (overview, architecture, decisions, specs, review policy). Decisions and specs belong in the repo, not outside it."
fi

jq -nc --arg m "$MSG" '{continue:true,suppressOutput:true,hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$m}}'
