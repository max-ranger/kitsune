#!/bin/bash
# Tests for scripts/catalogue.sh (R19): the committed catalogue is current, a changed
# description makes --check fail, and the table holds every skill and agent.
# It also reads the frontmatter of every skill and agent with a strict YAML reader.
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
# The engine's own reader forgives a frontmatter value that is not valid YAML, such as an unquoted
# description that holds a colon and a space. A strict reader refuses the whole file. So every skill
# and agent file is read here with Ruby's reader, from its standard library, and the description it
# reads is the one the catalogue shows.
# strict <file>: prints the description, or fails with the reader's reason on stderr.
strict() {
  ruby -ryaml -e '
    f = ARGV[0]
    text = File.read(f, encoding: "UTF-8")
    abort "#{f}: is not UTF-8" unless text.valid_encoding?
    m = text.match(/\A---\n(.*?)\n---\n/m) or abort "#{f}: has no frontmatter"
    begin
      d = YAML.safe_load(m[1])
    rescue Psych::Exception => e
      abort "#{f}: #{e.message}"
    end
    abort "#{f}: has no description that is a text" unless d.is_a?(Hash) && d["description"].is_a?(String)
    puts d["description"]' "$1"
}
if ruby -ryaml -e 1 >/dev/null 2>&1; then
  for f in "$PLUGIN"/skills/*/SKILL.md "$PLUGIN"/agents/*.md; do
    n=${f#"$PLUGIN"/}
    case $n in
      skills/*) kind=skill; name=$(basename "$(dirname "$f")") ;;
      *) kind=agent; name=$(basename "$f" .md) ;;
    esac
    if ! d=$(strict "$f" 2>"$T/err"); then
      FAIL=$((FAIL + 1))
      echo "FAIL  $n: a strict YAML reader refuses the frontmatter, for the reason below. A value that holds a colon and a space goes in a block: the key with >- after it, then the text on the next line, two spaces in"
      sed 's/^/      /' "$T/err"
      continue
    fi
    # The catalogue joins the lines of a block with a space and escapes a pipe.
    d=${d//$'\n'/ }; d=${d//|/\\|}
    row=$(grep -F -- "| \`kitsune:$name\` | $kind | " "$CAT")
    if [[ $row == *" | $d |" ]]; then
      PASS=$((PASS + 1))
    else
      FAIL=$((FAIL + 1))
      echo "FAIL  $n: its row in the catalogue does not end in the description a strict YAML reader reads"
    fi
  done
  # A description that holds a colon and a space: refused as a plain value, read whole as a block.
  printf -- '---\nname: x\ndescription: Use when it runs instead: the brief. Not for a fix.\n---\nbody\n' > "$T/plain.md"
  printf -- '---\nname: x\ndescription: >-\n  Use when it runs instead: the brief. Not for a fix.\n---\nbody\n' > "$T/block.md"
  ok "a plain description with a colon and a space is refused" "! strict '$T/plain.md' >/dev/null 2>'$T/err'"
  ok "the refusal names the file and the reader's reason" "grep -q 'plain.md: .*mapping values are not allowed' '$T/err'"
  ok "the same description as a block is read whole" "[ \"\$(LC_ALL=C strict '$T/block.md' 2>&1)\" = 'Use when it runs instead: the brief. Not for a fix.' ]"
else
  echo "skip  the strict YAML read of the frontmatter (no ruby that loads its YAML library)"
fi
ok "R19 the third-party skills are listed" "grep -qE '^\\| \`impeccable:impeccable\` \\| skill \\| yes \\|' '$CAT' && grep -qE '^\\| \`frontend-design:frontend-design\` \\|' '$CAT' && grep -qE '^\\| \`vue-best-practices:vue-best-practices\` \\|' '$CAT' && grep -qE '^\\| \`dart-flutter:flutter-fix-layout-issues\` \\|' '$CAT' && grep -qE '^\\| \`claude-md-management:claude-md-improver\` \\|' '$CAT' && grep -qE '^\\| \`claude-code-setup:claude-automation-recommender\` \\|' '$CAT'"
ok "R19 every row has four cells" "[ -z \"\$(grep '^| \`' '$CAT' | awk -F' [|] ' 'NF != 4')\" ]"

echo "catalogue tests: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
