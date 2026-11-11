#!/bin/bash
# Tests scripts/cleanup-containers.sh against a stub docker: it logs every call, answers
# `ps -a`, `network ls` and `volume ls` with the names in a world file that match the
# --filter regex (as docker does), and fails a removal for every name listed in `fail`.
#   bash claude/plugins/kitsune/tests/cleanup-containers.test.sh
SCRIPT="$(cd "$(dirname "$0")/../scripts" && pwd)/cleanup-containers.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-containers.XXXXXX")
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/nodocker"
cat > "$T/bin/docker" <<STUB
#!/bin/sh
echo "\$*" >> "$T/calls"
case "\$1 \$2" in
  "info ") exit "\${DOCKER_INFO_EXIT:-0}" ;;
  "ps -a") kind=containers ;;
  "network ls") kind=networks ;;
  "volume ls") kind=volumes ;;
  "rm -f"|"network rm"|"volume rm")
    for n in "\$@"; do grep -qxF -- "\$n" "$T/fail" 2>/dev/null && { echo "Error: \$n is busy" >&2; exit 1; }; done
    exit 0 ;;
  *) exit 0 ;;
esac
re=\$(printf '%s\n' "\$@" | sed -n 's/^name=//p')
[ -f "$T/world.\$kind" ] && grep -E -- "\$re" "$T/world.\$kind"
exit 0
STUB
chmod +x "$T/bin/docker"
OLD_PATH=$PATH
PASS=0; FAIL=0
check() {  # check <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}
reset() { rm -f "$T/calls" "$T/fail" "$T"/world.*; }
calls() { [ -f "$T/calls" ] && cat "$T/calls"; }

# ── a name nothing matches: looks, removes nothing, exits 0 ──
reset; PATH="$T/bin:$OLD_PATH"
printf 'other\n' > "$T/world.containers"
out=$(bash "$SCRIPT" kitsune feat/x 2>&1); rc=$?
check "no match: exit 0" 0 "$rc"
check "no match: prints nothing" "" "$out"
check "no match: lists, removes nothing" "$(printf 'info\nps -a --format {{.Names}} --filter name=^kitsune-feat-x([-_]|$)\nnetwork ls --format {{.Name}} --filter name=^kitsune-feat-x([-_]|$)\nvolume ls --format {{.Name}} --filter name=^kitsune-feat-x([-_]|$)')" "$(calls)"

# ── the branch's names go, alone or as a prefix before - or _; a longer slug stays ──
reset
printf 'kitsune-feat-x-db-1\nkitsune-feat-xy-db-1\nkitsune-feat-x\nother\n' > "$T/world.containers"
printf 'kitsune-feat-x_default\nkitsune-feat-xy_default\nbridge\n' > "$T/world.networks"
printf 'kitsune-feat-x_pgdata\nkitsune-feat-x-cache\nkitsune-feat-xy_pgdata\n' > "$T/world.volumes"
out=$(bash "$SCRIPT" kitsune feat/x 2>&1); rc=$?
check "match: exit 0" 0 "$rc"
check "match: prints what it removed" "$(printf 'kitsune-feat-x-db-1\nkitsune-feat-x\nkitsune-feat-x_default\nkitsune-feat-x_pgdata\nkitsune-feat-x-cache')" "$out"
check "match: containers, then networks, then volumes" "$(printf 'rm -f -v kitsune-feat-x-db-1 kitsune-feat-x\nnetwork rm kitsune-feat-x_default\nvolume rm kitsune-feat-x_pgdata kitsune-feat-x-cache')" "$(calls | grep -E '^(rm|network rm|volume rm)')"

# ── a dot in the branch name is a dot, not any character ──
reset
printf 'kitsune-fix-v1.2-db\nkitsune-fix-v1x2-db\n' > "$T/world.containers"
out=$(bash "$SCRIPT" kitsune fix/v1.2 2>&1)
check "dot: only the dotted name" "kitsune-fix-v1.2-db" "$out"

# ── a removal that fails: the rest is still tried, exit 1, docker's message on stderr ──
reset
printf 'kitsune-feat-x-db-1\n' > "$T/world.containers"
printf 'kitsune-feat-x_default\n' > "$T/world.networks"
printf 'kitsune-feat-x_pgdata\n' > "$T/world.volumes"
echo 'kitsune-feat-x_default' > "$T/fail"
out=$(bash "$SCRIPT" kitsune feat/x 2>"$T/err"); rc=$?
check "failure: exit 1" 1 "$rc"
check "failure: the others are removed" "$(printf 'kitsune-feat-x-db-1\nkitsune-feat-x_pgdata')" "$out"
check "failure: docker's message" "Error: kitsune-feat-x_default is busy" "$(cat "$T/err")"

# ── docker not running, or not installed: nothing to do, exit 0 ──
reset
printf 'kitsune-feat-x\n' > "$T/world.containers"
out=$(DOCKER_INFO_EXIT=1 bash "$SCRIPT" kitsune feat/x 2>&1); rc=$?
check "docker down: exit 0" 0 "$rc"
check "docker down: nothing listed or removed" "info" "$(calls)"
reset; PATH="$T/nodocker:/usr/bin:/bin"
out=$(bash "$SCRIPT" kitsune feat/x 2>&1); rc=$?
check "no docker: exit 0" 0 "$rc"
check "no docker: no call" "" "$(calls)"
PATH="$T/bin:$OLD_PATH"

# ── usage ──
bash "$SCRIPT" kitsune >/dev/null 2>&1; check "one argument: exit 2" 2 "$?"
bash "$SCRIPT" kitsune '' >/dev/null 2>&1; check "empty branch: exit 2" 2 "$?"

PATH=$OLD_PATH
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
