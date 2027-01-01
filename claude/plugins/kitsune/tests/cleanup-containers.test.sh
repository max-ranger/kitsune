#!/bin/bash
# Tests scripts/cleanup-containers.sh against a stub docker. A world file holds one resource a
# line: its name, its compose project and its kitsune.cleanup label, with tabs between. The stub
# logs every call, answers `ps -a`, `network ls` and `volume ls` with the names, compares a
# label filter by the whole value (as docker 29 was seen to do) and fails a removal for every
# name listed in `fail`.
#   bash claude/plugins/kitsune/tests/cleanup-containers.test.sh
SCRIPT="$(cd "$(dirname "$0")/../scripts" && pwd)/cleanup-containers.sh"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-containers.XXXXXX")
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/nodocker" "$T/norepo"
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
[ -f "$T/world.\$kind" ] || exit 0
label=\$(printf '%s\n' "\$@" | sed -n 's/^label=//p')
format=\$(printf '%s\n' "\$@" | grep '^{{')
awk -F'\t' -v label="\$label" -v format="\$format" '
  label != "" {
    key = substr(label, 1, index(label, "=") - 1); value = substr(label, index(label, "=") + 1)
    got = key == "com.docker.compose.project" ? \$2 : key == "kitsune.cleanup" ? \$3 : ""
    if (got != value) next
  }
  { if (index(format, "|")) print \$1 "|" \$2 \$3; else print \$1 }' "$T/world.\$kind"
STUB
chmod +x "$T/bin/docker"
OLD_PATH=$PATH
PASS=0; FAIL=0
check() {  # check <label> <want> <got>
  if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s\n  want: %s\n  got:  %s\n' "$1" "$2" "$3"; fi
}
reset() { rm -f "$T/calls" "$T/fail" "$T/err" "$T"/world.*; }
removals() { [ -f "$T/calls" ] && grep -E '^(rm|network rm|volume rm)' "$T/calls"; }
# world <kind> <name> [<compose project> [<kitsune.cleanup label>]]
world() { printf '%s\t%s\t%s\n' "$2" "${3:-}" "${4:-}" >> "$T/world.$1"; }
# clean <project> <branch>: runs the script outside any repo, stdout in OUT, stderr in ERR, exit code in RC
clean() { OUT=$(cd "$T/norepo" && bash "$SCRIPT" "$@" 2>"$T/err"); RC=$?; ERR=$(cat "$T/err"); }
PATH="$T/bin:$OLD_PATH"

# ── nothing is the branch's: removes nothing, exits 0 ──
reset; world containers other; world networks bridge
clean kitsune feat/x
check "no match: exit 0" 0 "$RC"
check "no match: prints nothing" "" "$OUT$ERR"
check "no match: no removal" "" "$(removals)"

# ── the three signs: the exact name, the compose project, the kitsune.cleanup label ──
reset
world containers kitsune-feat-x
world containers kitsune-feat-x-db-1 kitsune-feat-x
world containers pg-scratch '' kitsune-feat-x
world containers other
world networks kitsune-feat-x_default kitsune-feat-x
world networks bridge
world volumes kitsune-feat-x_pgdata kitsune-feat-x
world volumes scratch-data '' kitsune-feat-x
clean kitsune feat/x
check "owned: exit 0" 0 "$RC"
check "owned: prints what it removed" "$(printf 'kitsune-feat-x\nkitsune-feat-x-db-1\npg-scratch\nkitsune-feat-x_default\nkitsune-feat-x_pgdata\nscratch-data')" "$OUT"
check "owned: containers, then networks, then volumes" "$(printf 'rm -f -v kitsune-feat-x kitsune-feat-x-db-1 pg-scratch\nnetwork rm kitsune-feat-x_default\nvolume rm kitsune-feat-x_pgdata scratch-data')" "$(removals)"
check "owned: nothing is left alone" "" "$ERR"

# ── another branch whose slug starts with this one's keeps everything it has ──
reset
world containers demo-feat-auth-db-1 demo-feat-auth
world containers demo-feat-auth-v2-db-1 demo-feat-auth-v2
world containers demo-feat-auth-v2
world networks demo-feat-auth_default demo-feat-auth
world networks demo-feat-auth-v2_default demo-feat-auth-v2
world volumes demo-feat-auth_pgdata demo-feat-auth
world volumes demo-feat-auth-v2_pgdata demo-feat-auth-v2
world volumes demo-feat-auth-v2-uploads '' demo-feat-auth-v2
clean demo feat/auth
check "longer slug: exit 0" 0 "$RC"
check "longer slug: only the branch's own go" "$(printf 'demo-feat-auth-db-1\ndemo-feat-auth_default\ndemo-feat-auth_pgdata')" "$OUT"
check "longer slug: no removal names the other branch" "" "$(removals | grep -- '-v2')"
# and the other way round: cleaning the longer branch leaves the shorter one's
reset
world containers demo-feat-auth-db-1 demo-feat-auth
world containers demo-feat-auth-v2-db-1 demo-feat-auth-v2
world volumes demo-feat-auth_pgdata demo-feat-auth
clean demo feat/auth-v2
check "shorter slug stays" "demo-feat-auth-v2-db-1" "$OUT"

# ── a name that only starts with the slug and has no label: it stays and is named ──
reset
world containers kitsune-feat-x-db-1 kitsune-feat-x
world containers kitsune-feat-x-tool
world volumes kitsune-feat-x-cache
world volumes kitsune-feat-x_legacy
world volumes kitsune-feat-xy-cache
clean kitsune feat/x
check "no label: exit 0" 0 "$RC"
check "no label: only the labelled one goes" "kitsune-feat-x-db-1" "$OUT"
check "no label: what stays is named, and a longer slug's is not" "cleanup-containers: left alone, no label says they are of feat/x: kitsune-feat-x-tool kitsune-feat-x-cache kitsune-feat-x_legacy" "$ERR"

# ── a dot in the branch name is a dot, not any character ──
reset; world containers kitsune-fix-v1.2; world containers kitsune-fix-v1x2
clean kitsune fix/v1.2
check "dot: only the dotted name" "kitsune-fix-v1.2" "$OUT"

# ── a removal that fails: the rest is still tried, exit 1, docker's message on stderr ──
reset
world containers kitsune-feat-x-db-1 kitsune-feat-x
world networks kitsune-feat-x_default kitsune-feat-x
world volumes kitsune-feat-x_pgdata kitsune-feat-x
echo 'kitsune-feat-x_default' > "$T/fail"
clean kitsune feat/x
check "failure: exit 1" 1 "$RC"
check "failure: the others are removed" "$(printf 'kitsune-feat-x-db-1\nkitsune-feat-x_pgdata')" "$OUT"
check "failure: docker's message" "Error: kitsune-feat-x_default is busy" "$ERR"

# ── two branches of the repo give one slug: nothing is removed, whichever of them is cleaned ──
G="$T/repo"; git init -q "$G"; git -C "$G" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
git -C "$G" branch feat/a-b; git -C "$G" update-ref refs/remotes/origin/feat/a-b HEAD
reset; world containers demo-feat-a-b-db-1 demo-feat-a-b
OUT=$(cd "$G" && bash "$SCRIPT" demo feat/a-b 2>"$T/err"); RC=$?
check "one branch and its own remote ref: it is cleaned" "0 demo-feat-a-b-db-1" "$RC $OUT"
git -C "$G" update-ref refs/remotes/origin/feat-a/b HEAD
reset; world containers demo-feat-a-b-db-1 demo-feat-a-b
OUT=$(cd "$G" && bash "$SCRIPT" demo feat/a-b 2>"$T/err"); RC=$?
check "same slug: exit 1" 1 "$RC"
check "same slug: nothing printed as removed" "" "$OUT"
check "same slug: no removal" "" "$(removals)"
check "same slug: the reason" "cleanup-containers: the branch feat-a/b gives the name demo-feat-a-b too, so nothing is removed" "$(cat "$T/err")"

# ── docker not running, or not installed: nothing to do, exit 0 ──
reset; world containers kitsune-feat-x
OUT=$(cd "$T/norepo" && DOCKER_INFO_EXIT=1 bash "$SCRIPT" kitsune feat/x 2>&1); RC=$?
check "docker down: exit 0" 0 "$RC"
check "docker down: nothing listed or removed" "info" "$(cat "$T/calls")"
reset; PATH="$T/nodocker:/usr/bin:/bin"
clean kitsune feat/x
check "no docker: exit 0" 0 "$RC"
check "no docker: no call" "" "$(cat "$T/calls" 2>/dev/null)"
PATH="$T/bin:$OLD_PATH"

# ── usage ──
bash "$SCRIPT" kitsune >/dev/null 2>&1; check "one argument: exit 2" 2 "$?"
bash "$SCRIPT" kitsune '' >/dev/null 2>&1; check "empty branch: exit 2" 2 "$?"

PATH=$OLD_PATH
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
