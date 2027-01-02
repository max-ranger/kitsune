#!/usr/bin/env bash
# Runs every check this repo has. Exit code is the first failure.
set -u
cd "$(dirname "$0")"
P=claude/plugins/kitsune
rc=0
run() { echo "== $*"; "$@" || { rc=1; echo "FAILED: $*"; }; }
run bash $P/tests/git-gates.test.sh
run bash $P/tests/git-hooks.test.sh
run bash $P/tests/verify-gate.test.sh
run bash $P/tests/loop-guard.test.sh
run bash $P/tests/config-protection.test.sh
run bash $P/tests/run-records.test.sh
run bash $P/tests/session-replay.test.sh
run bash $P/tests/hook-bench.test.sh
run bash $P/tests/cleanup-containers.test.sh
run bash $P/tests/tree-snapshot.test.sh
run bash $P/tests/own-send-back.test.sh
run bash $P/tests/vendor-pstack.test.sh
run bash $P/tests/vendor-gstack.test.sh
run bash $P/tests/install-dotnet.test.sh
run bash $P/tests/instruction-load.test.sh
run bash $P/scripts/instruction-load.sh --check 4000
run bash $P/tests/catalogue.test.sh
run bash $P/scripts/catalogue.sh --check
if command -v bm >/dev/null 2>&1 || [ -x "$HOME/.local/bin/bm" ]; then run bash $P/tests/brain.test.sh; else echo "== skip brain (Basic Memory's bm not installed)"; fi
if command -v dotnet >/dev/null 2>&1; then run bash $P/tests/format-on-save.test.sh; else echo "== skip format-on-save (no dotnet)"; fi
if command -v shellcheck >/dev/null 2>&1; then run shellcheck -S warning $P/scripts/*.sh $P/git-hooks/* bootstrap/install.sh bootstrap/scripts/install-dotnet.sh; else echo "== skip shellcheck (not installed)"; fi
if command -v claude >/dev/null 2>&1; then run claude plugin validate $P; run claude plugin validate .; run claude plugin test $P; else echo "== skip claude plugin validate and test (claude not on PATH)"; fi
exit $rc
