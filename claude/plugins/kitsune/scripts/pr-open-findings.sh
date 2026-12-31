#!/bin/bash
# Rewrites the section `## Open findings` of a pull request's text and nothing else in it.
#   bash scripts/pr-open-findings.sh 104 <file with the section's text>
# The section is the block from the line `<!-- open-findings:start -->` through the line
# `<!-- open-findings:end -->`, which the pipeline writes itself. A text with no marker
# line and no such heading gets the block above its first line. Prints one line that says
# whether the section was replaced, added or left unchanged. Exit 0 on success, also when
# nothing had to change. Exit 1, with the reason on stderr, when gh could not read or write
# the text, or when the text has a section without a clean pair of marker lines: where it
# ends is never guessed. Exit 2 on a wrong call, before gh is called. A section file that
# holds a marker line is one: the next rewrite would refuse what this one wrote.
set -u
export LC_ALL=C  # the text is bytes
usage() { echo "usage: pr-open-findings.sh <pr number> <section file>" >&2; exit 2; }
[ $# -eq 2 ] || usage
case $1 in ''|*[!0-9]*) usage ;; esac
[ -f "$2" ] && [ -r "$2" ] && [ -s "$2" ] || usage
grep -qxF -e '<!-- open-findings:start -->' -e $'<!-- open-findings:start -->\r' \
  -e '<!-- open-findings:end -->' -e $'<!-- open-findings:end -->\r' < "$2"
[ $? -eq 1 ] || usage  # only "no such line" goes on
unread() { echo "pr-open-findings: could not read the text of PR $1" >&2; exit 1; }
unwritten() { echo "pr-open-findings: could not write the text of PR $1" >&2; exit 1; }

T=$(mktemp -d "${TMPDIR:-/tmp}/pr-open-findings.XXXXXX") || unread "$1"
trap 'rm -rf "$T"' EXIT
# Straight into a file: `$(...)` would drop the line breaks at the end, and --jq would add one.
gh pr view "$1" --json body --template '{{.body}}' > "$T/old" || unread "$1"

# The lines of the two markers, 0 and 0 for a text without a section. Only the numbers come
# from awk: head and tail then copy the rest byte for byte.
lines=$(awk '{ line = $0; sub(/\r$/, "", line) }
  line == "<!-- open-findings:start -->" { starts++; from = NR }
  line == "<!-- open-findings:end -->" { ends++; to = NR }
  line == "## Open findings" { headings++ }
  END {
    if (starts == 1 && ends == 1 && from < to) print from, to
    else if (starts + ends + headings == 0) print 0, 0
    else print "unclear"
  }' "$T/old") || unread "$1"
if [ "$lines" = unclear ]; then
  echo "pr-open-findings: the text of PR $1 has a section without a clean pair of marker lines, nothing changed" >&2
  exit 1
fi
from=${lines% *}; to=${lines#* }

block() {  # block <section file>
  printf '<!-- open-findings:start -->\n## Open findings\n\n' && cat < "$1" || return 1
  [ -z "$(tail -c 1 < "$1")" ] || echo
  printf '\n<!-- open-findings:end -->\n'
}
build() {  # build <section file>: the new text. A step that fails leaves a cut text, which is never sent.
  if [ "$from" -gt 1 ]; then head -n $((from - 1)) "$T/old" || return 1; fi
  block "$1" || return 1
  if [ "$from" -eq 0 ]; then echo; cat "$T/old"; else tail -n "+$((to + 1))" "$T/old"; fi
}
build "$2" > "$T/new" || unwritten "$1"

if cmp -s "$T/old" "$T/new"; then
  done=unchanged
else
  gh pr edit "$1" --body-file "$T/new" >/dev/null || unwritten "$1"
  if [ "$from" -gt 0 ]; then done=replaced; else done=added; fi
fi
echo "pr-open-findings: PR $1, section $done"
