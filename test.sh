#!/usr/bin/env bash
# Runs every check this repo has. Exit code is the first failure.
set -u
cd "$(dirname "$0")"
P=claude/plugins/ranger-claude
rc=0
run() { echo "== $*"; "$@" || { rc=1; echo "FAILED: $*"; }; }
run bash $P/tests/git-gates.test.sh
run bash $P/tests/verify-gate.test.sh
run bash $P/tests/config-protection.test.sh
if command -v dotnet >/dev/null 2>&1; then run bash $P/tests/format-on-save.test.sh; else echo "== skip format-on-save (no dotnet)"; fi
if command -v shellcheck >/dev/null 2>&1; then run shellcheck -S warning $P/scripts/*.sh; else echo "== skip shellcheck (not installed)"; fi
if command -v claude >/dev/null 2>&1; then run claude plugin validate $P; run claude plugin validate claude/plugins/kitsune; run claude plugin validate .; run claude plugin test claude/plugins/kitsune; else echo "== skip claude plugin validate and test (claude not on PATH)"; fi
exit $rc
