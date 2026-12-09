#!/bin/bash
# Tests for scripts/catalogue.sh (R19): the committed catalogue is current, a changed
# description makes --check fail, and the table holds every skill and agent.
#   bash claude/plugins/kitsune/tests/catalogue.test.sh
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
PLUGIN="$(cd "$HERE/.." && pwd)"
T=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-catalogue.XXXXXX")
trap 'rm -rf "$T"' EXIT

PASS=0; FAIL=0
ok() { if eval "$2"; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL  $1"; fi; }
CAT="$PLUGIN/references/catalogue.md"

ok "R19 --check passes on the committed catalogue" "bash '$PLUGIN/scripts/catalogue.sh' --check >/dev/null 2>&1"

# A copy of the plugin with one description changed.
mkdir -p "$T/plugin"
cp -R "$PLUGIN/scripts" "$PLUGIN/skills" "$PLUGIN/agents" "$PLUGIN/references" "$T/plugin/"
perl -pi -e 's/^description: .*/description: Use when a test changed this line./ if $. < 5' "$T/plugin/skills/feature/SKILL.md"
ok "R19 --check fails after a description is edited" "! bash '$T/plugin/scripts/catalogue.sh' --check >/dev/null 2>&1"
ok "R19 --check names the stale file" "bash '$T/plugin/scripts/catalogue.sh' --check 2>&1 | grep -q 'catalogue.md is stale'"
bash "$T/plugin/scripts/catalogue.sh" >/dev/null 2>&1
ok "R19 regenerating picks up the new description" "grep -qF '| \`kitsune:feature\` | skill | yes | Use when a test changed this line. |' '$T/plugin/references/catalogue.md'"
ok "R19 after regenerating --check passes" "bash '$T/plugin/scripts/catalogue.sh' --check >/dev/null 2>&1"
ok "R19 the committed file is untouched by the copy" "! grep -q 'a test changed this line' '$CAT'"
rm -rf "$T/plugin/skills/grill"
ok "R19 a removed skill makes --check fail" "! bash '$T/plugin/scripts/catalogue.sh' --check >/dev/null 2>&1"

# Every skill and agent of the plugin has one row, with the right invocation flag.
for f in "$PLUGIN"/skills/*/SKILL.md; do
  n=$(basename "$(dirname "$f")")
  ok "R19 skill $n is listed" "grep -qE '^\\| \`kitsune:$n\` \\| skill \\| (yes|no) \\| .+ \\|\$' '$CAT'"
done
for f in "$PLUGIN"/agents/*.md; do
  n=$(basename "$f" .md)
  ok "R19 agent $n is listed" "grep -qE '^\\| \`kitsune:$n\` \\| agent \\| yes \\| .+ \\|\$' '$CAT'"
done
ok "R19 a skill with disable-model-invocation is marked no" "grep -qE '^\\| \`kitsune:queue\` \\| skill \\| no \\|' '$CAT'"
ok "R19 a skill off the menu is still model-invocable" "grep -qE '^\\| \`kitsune:grill\` \\| skill \\| yes \\|' '$CAT'"
# The engine ignores permissionMode, hooks and mcpServers in a plugin's agent file, and a file
# without effort takes the session's. So no agent carries the three, and every agent names one.
fm() { awk '/^---$/ { n++; next } n == 1' "$1"; }
for f in "$PLUGIN"/agents/*.md; do
  n=$(basename "$f" .md)
  ok "agent $n names its effort" "fm '$f' | grep -qE '^effort: (low|medium|high|xhigh|max)\$'"
  ok "agent $n carries no field the engine ignores" "! fm '$f' | grep -qE '^(permissionMode|hooks|mcpServers):'"
done
ok "R19 the third-party skills are listed" "grep -qE '^\\| \`impeccable:impeccable\` \\| skill \\| yes \\|' '$CAT' && grep -qE '^\\| \`frontend-design:frontend-design\` \\|' '$CAT' && grep -qE '^\\| \`vue-best-practices:vue-best-practices\` \\|' '$CAT' && grep -qE '^\\| \`dart-flutter:flutter-fix-layout-issues\` \\|' '$CAT' && grep -qE '^\\| \`claude-md-management:claude-md-improver\` \\|' '$CAT' && grep -qE '^\\| \`claude-code-setup:claude-automation-recommender\` \\|' '$CAT'"
ok "R19 every row has four cells" "[ -z \"\$(grep '^| \`' '$CAT' | awk -F' [|] ' 'NF != 4')\" ]"

echo "catalogue tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
