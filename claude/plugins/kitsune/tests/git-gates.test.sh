#!/bin/bash
# Synthetic-input tests for the git gates: every case pipes a PreToolUse Bash JSON
# into each gate, run from a throwaway session repo, and checks the decision.
# Needs bash + jq + git (npm for the pre-commit test cases).
#   bash claude/plugins/kitsune/tests/git-gates.test.sh
SCRIPTS="$(cd "$(dirname "$0")/../scripts" && pwd)"
T=$(mktemp -d "${TMPDIR:-/tmp}/ranger-gates.XXXXXX")
export KITSUNE_STATE="$T/state"
trap 'rm -rf "$T"' EXIT
# The machine's git config (signing, hooks, excludes) stays out of the throwaway repos.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
# a session launched with the review bypass must not turn every review case into allow
unset RANGER_SKIP_REVIEW CLAUDE_PROJECT_DIR
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

# S: the session's repo, on a feature branch, nothing staged, lib.sh modified (unstaged).
S="$T/session"
git init -q -b feature "$S"
echo 'echo hi' > "$S/lib.sh"
git -C "$S" add lib.sh && git -C "$S" commit -qm init
echo 'echo changed' >> "$S/lib.sh"
# R: the repo a command targets (a space in its path), on main with a develop branch,
# with a .env (the secret scan is a git hook now: the gate allows), .DS_Store (hygiene: ask), app.ts (review: deny) and a
# package.json whose tests fail with two lines of output (pre-commit: deny, as valid JSON) staged.
R="$T/tar get"
git init -q -b main "$R"
echo r > "$R/README.md"
git -C "$R" add README.md && git -C "$R" commit -qm init && git -C "$R" branch develop
echo 'SECRET=1' > "$R/.env"; : > "$R/.DS_Store"; echo 'export const a = 1' > "$R/app.ts"
echo '{"scripts":{"test":"echo first line; echo second line; exit 1"}}' > "$R/package.json"
git -C "$R" add -f .env .DS_Store app.ts package.json

# A: nothing staged; what a `git add` in the command would bring is in the worktree:
# a .env, a .DS_Store, app.ts, new.js with a token, a modified config.js with a key,
# docs.md, sub/page.ts, and a deleted id.pem (removing a key file is not staging one). Its eslint always fails, so pre-commit denies any staged JS/TS.
# The secret literals are built at run time so this file does not trip the secret scan.
A="$T/adds"
git init -q -b feature "$A"
printf 'node_modules/\n' > "$A/.gitignore"; echo '{"name":"a"}' > "$A/package.json"
echo 'export default {}' > "$A/config.js"; echo a > "$A/README.md"; echo k > "$A/id.pem"
git -C "$A" add -A && git -C "$A" commit -qm init && rm "$A/id.pem"
mkdir -p "$A/sub" "$A/node_modules/.bin"
printf '#!/bin/sh\nn=0; while [ "$n" -lt "${ESLINT_STUB_LINES:-0}" ]; do n=$((n + 1)); echo "lint $n"; done\nexit 1\n' > "$A/node_modules/.bin/eslint"; chmod +x "$A/node_modules/.bin/eslint"
printf 'export const aws = "%s%s"\n' AKIA ABCDEFGHIJKLMNOP >> "$A/config.js"
printf 'export const t = "%s%s"\n' ghp_ abcdefghijklmnopqrstuvwxyz0123 > "$A/new.js"
echo 'SECRET=1' > "$A/.env"; : > "$A/.DS_Store"; echo 'export const a = 1' > "$A/app.ts"
echo '# notes' > "$A/docs.md"; echo 'export const p = 1' > "$A/sub/page.ts"

# G: a repo on the branch the desktop app names a side session's worktree after, with a compose file
# that names its project; U has one that does not.
G="$T/gen"
git init -q -b claude/thing-ab12cd "$G"
echo g > "$G/README.md"; printf 'name: ranger\nservices: {}\n' > "$G/compose.yaml"
mkdir -p "$G/infra"; printf 'name: ranger-infra\n' > "$G/infra/compose.yaml"
git -C "$G" add -A && git -C "$G" commit -qm init
U="$T/unnamed"; mkdir -p "$U"; printf 'services: {}\n' > "$U/compose.yaml"

PRE=deny; command -v npm >/dev/null 2>&1 || { PRE=allow; echo "npm not on PATH: pre-commit cases expect allow"; }
GATES="security-gate git-hooks-gate commit-hygiene review-gate pre-commit-checks"
PASS=0; FAIL=0
# From here on the kitsune git hooks are in effect in every repo (the git-hooks gate's
# check), as on a machine where the bootstrap step ran. The setup commits above ran without.
HOOKS="$(cd "$SCRIPTS/../git-hooks" && pwd)"
printf '[core]\n\thooksPath = %s\n' "$HOOKS" > "$T/gitconfig"
export GIT_CONFIG_GLOBAL="$T/gitconfig"

# decide <gate> <cwd> <command>: allow (no output) | ask | deny | badjson | exit<n>
decide() {
  local out rc
  out=$(cd "$2" && jq -nc --arg c "$3" --arg d "$2" \
    '{session_id:"test",cwd:$d,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' \
    | bash "$SCRIPTS/$1.sh" 2>/dev/null)
  rc=$?
  [ "$rc" -eq 0 ] || { echo "exit$rc"; return; }
  [ -z "$out" ] && { echo allow; return; }
  printf '%s' "$out" | jq -er '.hookSpecificOutput.permissionDecision' 2>/dev/null || echo badjson
}

# expect <label> <cwd> <command> <decision per gate, in $GATES order; - skips it>
expect() {
  local label=$1 cwd=$2 cmd=$3 g want got; shift 3
  for g in $GATES; do
    want=$1; shift
    [ "$want" = - ] && continue
    got=$(decide "$g" "$cwd" "$cmd")
    if [ "$got" = "$want" ]; then PASS=$((PASS + 1))
    else FAIL=$((FAIL + 1)); printf 'FAIL  %-44s %-18s want %-5s got %s\n' "$label" "$g" "$want" "$got"; fi
  done
}
# evaluated against R; lint/tests only run when R is the session's own repo
r_commit() { local p=allow; [ "$2" = "$R" ] && p=$PRE; expect "$1" "$2" "$3" allow allow ask deny "$p"; }
s_commit() { expect "$1" "$2" "$3" allow allow allow allow allow; } # evaluated against S

# ── commits: every form decides like the plain one, against the repo it targets ──
r_commit "plain commit in R"                "$R" "git commit -m x"
s_commit "plain commit in S"                "$S" "git commit -m x"
r_commit "git -C R commit"                  "$S" "git -C '$R' commit -m x"
s_commit "git -C S commit from R"           "$R" "git -C '$S' commit -m x"
r_commit "git -C ../R (relative) commit"    "$S" "git -C '../tar get' commit -m x"
r_commit "git -c k=v commit"                "$R" "git -c commit.gpgsign=false commit -m x"
r_commit "git -C R -c k=v --no-pager commit" "$S" "git -C \"$R\" -c a.b=c --no-pager commit -m x"
r_commit "cd R && git commit"               "$S" "cd \"$R\" && git commit -m x"
r_commit "commit in second half"            "$S" "git status && git -C '$R' commit -m x"
r_commit "(cd R && git commit); …"          "$S" "(cd '$R' && git commit -m x); git status"
s_commit "(cd R && …); git commit stays S"  "$S" "(cd '$R' && git status); git commit -m x"
r_commit "--git-dir/--work-tree commit"     "$S" "git --git-dir='$R/.git' --work-tree='$R' commit -m x"
r_commit "bash -c 'git -C R commit'"        "$S" "bash -c \"git -C '$R' commit -m x\""
r_commit "heredoc message naming git push"  "$S" "git -C '$R' commit -m \"\$(cat <<'EOF'
fix: a commit
git push --force origin main
EOF
)\""
r_commit "heredoc message with it's (parens)" "$S" "git -C '$R' commit -m \"\$(cat <<'EOF'
fix: it's (still) a commit
EOF
)\" && git status"
r_commit "commit -F - <<EOF naming a push"  "$S" "git -C '$R' commit -F - <<EOF
git -C '$R' push --force
EOF"
r_commit "commit -F - <<-EOF (tabbed end)"  "$S" "git -C '$R' commit -F - <<-EOF
git push --force
	EOF
git status"
expect "cat <<EOF > file: body is data"     "$S" "cat > notes.md <<'EOF'
git -C '$R' push --force
EOF"                                                                                   allow - - - -
r_commit "commit inside \$( )"              "$S" "out=\$(git -C '$R' commit -m x)"
# the other gates judge the session's repo, the git-hooks gate asks (R85)
expect "unknown \$VAR falls back to cwd"    "$S" "git -C \"\$NOPE\" commit -m x" allow ask allow allow allow
s_commit "negative: echo \"git commit\""    "$R" "echo \"git commit -m x\""
expect "commit -a counts unstaged lib.sh"   "$S" "git commit -am x" - - - deny -
expect "commit without -a: lib.sh unstaged" "$S" "git commit -m x"  - - - allow -

# ── push: force, main, current branch, against the repo it targets ──
expect "plain push --force"                 "$S" "git push --force"                        deny - - - -
expect "git -C R push --force"              "$S" "git -C '$R' push --force"                 deny - - - -
expect "git -C R push +refspec"             "$S" "git -C '$R' push origin +feature"         deny - - - -
expect "git -C R push --force-with-lease"   "$S" "git -C '$R' push --force-with-lease origin feature" allow - - - -
expect "plain push from S (feature)"        "$S" "git push"                                allow - - - -
expect "plain push from R (main, develop)"  "$R" "git push"                                allow - - - -
expect "git -C R push (main, develop)"      "$S" "git -C '$R' push"                         allow - - - -
expect "git -C S push from R (feature)"     "$R" "git -C '$S' push"                         allow - - - -
expect "git -C R push origin main"          "$S" "git -C '$R' push origin main"             allow - - - -
expect "git -C S push origin main"          "$R" "git -C '$S' push origin main"             ask - - - -

expect "git -C R push --tags (main)"        "$S" "git -C '$R' push --tags"                  allow - - - -
expect "git -C R push --all (develop)"      "$S" "git -C '$R' push --all"                   allow - - - -
expect "git -C S push --all"                "$R" "git -C '$S' push --all"                   ask - - - -
expect "git -C R push --mirror"             "$S" "git -C '$R' push --mirror"                deny - - - -
expect "push --repo origin main"            "$R" "git -C '$S' push --repo origin main"      ask - - - -
# develop only on a remote other than origin: the same lookup as the pre-push hook, so the hook decides (R51)
M="$T/upstream-dev"; git init -q -b main "$M"; echo m > "$M/README.md"
git -C "$M" add README.md && git -C "$M" commit -qm init && git -C "$M" update-ref refs/remotes/upstream/develop HEAD
expect "develop only on upstream: push origin main" "$S" "git -C '$M' push origin main"     allow - - - -
expect "develop only on upstream: plain push on main" "$M" "git push"                      allow - - - -
expect "bash <<EOF runs a force push"       "$S" "bash <<'EOF'
git -C '$R' push --force
EOF"                                                                                   deny - - - -
expect "bash <<< runs a force push"         "$S" "bash <<< \"git -C '$R' push --force\""  deny - - - -

# ── push to a repo the parser cannot resolve (a variable, cd -): ask, never judge the session's repo ──
expect "loop var -C push main, session R"   "$R" "for d in '$S'; do git -C \$d push origin main; done" ask - - - -
expect "-C \"\$X\" push main, session R"      "$R" "git -C \"\$X\" push origin main"          ask - - - -
expect "cd \$X && git push, session R"       "$R" "cd \$X && git push"                       ask - - - -
expect "cd - && git push, session S"        "$S" "cd - && git push"                         ask - - - -
expect "cd \$X && git -C . push main, R"      "$R" "cd \$X && git -C . push origin main"       ask - - - -
expect "cd \$X && git -C R push main"        "$S" "cd \$X && git -C '$R' push origin main"    allow - - - -
expect "cd \$X; cd R && git push main"       "$S" "cd \$X; cd '$R' && git push origin main"   allow - - - -
expect "cd R && git push origin main"       "$S" "cd '$R' && git push origin main"          allow - - - -
expect "(cd \$X && …); git push main, R"     "$R" "(cd \$X && git status); git push origin main" allow - - - -
expect "-C \$X push --force"                 "$S" "git -C \$X push --force"                  deny - - - -
expect "-C \$X push origin feature"          "$S" "git -C \$X push origin feature"           allow - - - -
expect "--git-dir=\$G push main, session R"   "$R" "git --git-dir=\$G push origin main"        ask - - - -
expect "cd \$X && --git-dir=R push main"     "$S" "cd \$X && git --git-dir='$R/.git' push origin main" allow - - - -
expect "cd \$X && bash -c push main, R"      "$R" "cd \$X && bash -c 'git push origin main'"  ask - - - -
expect "cd \$X && bash <<EOF push main, R"   "$R" "cd \$X && bash <<'EOF'
git push origin main
EOF"                                                                                   ask - - - -
expect "cd \$X && eval push main, R"         "$R" "cd \$X && eval git push origin main"       ask - - - -
expect "cd \$X && \$(push main), R"           "$R" "cd \$X && echo \$(git push origin main)"   ask - - - -
HOME="$R" \
expect "cd \$X; cd && push main, HOME=R"     "$S" "cd \$X; cd && git push origin main"        allow - - - -

# ── push of a branch the app named (claude/<slug>-<six hex>): the pre-push git hook judges it, the gate passes ──
expect "G: push (current, generated)"       "$G" "git push"                                allow - - - -
expect "G: push -u origin HEAD"             "$G" "git push -u origin HEAD"                 allow - - - -
expect "git -C G push from S"               "$S" "git -C '$G' push -u origin HEAD"          allow - - - -
expect "S: push a generated refspec"        "$S" "git push -u origin claude/x-abc123"       allow - - - -
expect "S: push HEAD:generated"             "$S" "git push origin HEAD:claude/x-abc123"    allow - - - -
expect "S: push HEAD:refs/heads/generated"  "$S" "git push origin HEAD:refs/heads/claude/x-abc123" allow - - - -
expect "G: rename, then push"               "$G" "git branch -m chore/thing && git push -u origin chore/thing" allow - - - -
expect "G: push generated:renamed"          "$G" "git push origin claude/thing-ab12cd:chore/thing" allow - - - -
expect "G: push --delete generated"         "$G" "git push origin --delete claude/thing-ab12cd" allow - - - -
expect "G: push -d generated"               "$G" "git push -d origin claude/thing-ab12cd"   allow - - - -
expect "G: push :generated"                 "$G" "git push origin :claude/thing-ab12cd"     allow - - - -
expect "S: six chars, not hex"              "$S" "git push -u origin claude/x-abcdeg"       allow - - - -
expect "S: claude/ without an id"           "$S" "git push -u origin claude/x"              allow - - - -
expect "S: an id under another type"        "$S" "git push -u origin feat/x-abc123"         allow - - - -
expect "G: repo unknown still asks"         "$G" "cd \$X && git push"                       ask - - - -

# ── containers without a name (loose text asks) ──
expect "docker run without --name"          "$S" "docker run --rm -it alpine sh"            ask - - - -
expect "docker run -p, no --name"           "$S" "docker run -d -p 5432:5432 postgres:16"   ask - - - -
expect "docker container run, no --name"    "$S" "docker container run --rm alpine true"    ask - - - -
expect "docker run in a later segment"      "$S" "cd x && docker run --rm alpine true; echo ok" ask - - - -
expect "docker run --name"                  "$S" "docker run --rm --name kitsune-e2e alpine true" allow - - - -
expect "docker run --name=…"                "$S" "docker run --name=kitsune-e2e -d postgres" allow - - - -
expect "docker run --name in a pipe"        "$S" "docker ps -a && docker run --name a img | grep x" allow - - - -
expect "not a docker run"                   "$S" "docker runner; echo docker running"       allow - - - -
expect "compose up, no project"             "$U" "docker compose up -d"                     ask - - - -
expect "compose -f file up, no project"     "$U" "docker compose -f compose.yaml up"        ask - - - -
expect "docker-compose up, no project"      "$U" "docker-compose up"                        ask - - - -
expect "compose run, no project"            "$U" "docker compose run --rm tool"             ask - - - -
expect "compose run -p (a port), no project" "$U" "docker compose run --rm -p 8080:80 web"  ask - - - -
expect "compose up, no file at all"         "$S" "docker compose up -d db"                  ask - - - -
expect "compose -p up"                      "$U" "docker compose -p kitsune-feat-x up -d"   allow - - - -
expect "compose --project-name -f up"       "$U" "docker compose --project-name kitsune-feat-x -f compose.yaml up" allow - - - -
expect "COMPOSE_PROJECT_NAME= up"           "$U" "COMPOSE_PROJECT_NAME=kitsune-feat-x docker compose up" allow - - - -
expect "compose up, name: in the file"      "$G" "docker compose up -d"                     allow - - - -
expect "compose -f infra, name: in it"      "$G" "docker compose -f infra/compose.yaml up -d" allow - - - -
expect "compose -f absolute, name: in it"   "$S" "docker compose -f '$G/infra/compose.yaml' up" allow - - - -
expect "compose -f base -f override, name: in base" "$U" "docker compose -f '$G/compose.yaml' -f compose.yaml up" allow - - - -
expect "cd infra && compose up, name: in it" "$G" "cd infra && docker compose up -d"           allow - - - -
expect "cd \$G && compose up, name: in it"   "$S" "cd '$G' && docker compose up -d"            allow - - - -
expect "cd infra && compose up, unnamed"    "$U" "mkdir -p infra && cd infra && docker compose up" ask - - - -
expect "compose down and ps"                "$U" "docker compose down -v; docker compose ps" allow - - - -
expect "compose -p up && -p run"            "$U" "docker compose -p x up -d && docker compose -p x run --rm tool" allow - - - -

# ── destructive asks ──
# A forced branch delete passes when its names are plain words and none is main, master or develop.
expect "plain branch -D"                    "$S" "git branch -D x"                         allow - - - -
expect "branch -D of two branches"          "$S" "git branch -D feat/x fix/y-2"            allow - - - -
expect "git -C R branch -D"                 "$S" "git -C '$R' branch -D x"                  allow - - - -
expect "git -C R branch --delete --force"   "$S" "git -C '$R' branch --delete --force x"    allow - - - -
expect "branch -d -f"                       "$S" "git branch -d -f x"                      allow - - - -
expect "branch -D -r of a tracking ref"     "$S" "git branch -D -r origin/feat/x"          allow - - - -
expect "the cleanup after a merge"          "$S" "git switch develop && git merge --ff-only origin/develop && git branch -D feat/x" allow - - - -
expect "git -C R branch -d"                 "$S" "git -C '$R' branch -d x"                  allow - - - -
expect "branch -D main"                     "$S" "git branch -D main"                      ask - - - -
expect "branch -D master"                   "$S" "git branch -D master"                    ask - - - -
expect "git -C R branch -D develop"         "$S" "git -C '$R' branch -D develop"            ask - - - -
expect "branch -D x main (one of two)"      "$S" "git branch -D feat/x main"               ask - - - -
expect "branch -D -- main"                  "$S" "git branch -D -- main"                   ask - - - -
expect "branch -d -f main"                  "$S" "git branch -d -f main"                   ask - - - -
expect "branch --delete --force develop"    "$S" "git branch --delete --force develop"     ask - - - -
expect "branch -D MAIN (macOS deletes main)" "$S" "git branch -D MAIN"                     ask - - - -
expect "branch -D -r origin/main"           "$S" "git branch -D -r origin/main"            ask - - - -
expect "branch -D -r origin/develop"        "$S" "git branch -D -r origin/develop"         ask - - - -
expect "branch -D \$B (name not readable)"  "$S" "git branch -D \"\$B\""                    ask - - - -
expect "branch -D feat/\$SLUG"              "$S" "git branch -D feat/\$SLUG"               ask - - - -
expect "branch -D \$(…)"                    "$S" "git branch -D \$(git branch --merged)"   ask - - - -
expect "branch -D feat/* (a glob)"          "$S" "git branch -D feat/*"                    ask - - - -
expect "branch -D without a name"           "$S" "git branch -D"                           ask - - - -
expect "sudo git branch -D x"               "$S" "sudo git branch -D x"                    ask - - - -
# Text the parser keeps as data gets the same test: the words behind `git branch -D`, up to the first quote.
expect "quoted branch -D of a plain name"   "$S" "ssh host 'git branch -D x'"              allow - - - -
expect "quoted branch -D of two plain names" "$S" "ssh host \"git branch -D feat/x fix/y-2\"" allow - - - -
expect "cd, ls and a test input that mentions it" "$S" "cd /tmp && ls old | head -5; printf '{\"tool_input\":{\"command\":\"git branch -D x\"},\"cwd\":\".\"}' | cat" allow - - - -
expect "a title that mentions it"           "$S" "gh pr create --title \"Chore: git branch -D stops asking\" --body-file /tmp/b.md" allow - - - -
expect "two texts on a line, both plain"    "$S" "for c in 'git branch -D feat/x' 'git branch -D a b'; do echo \"\$c\"; done" allow - - - -
expect "each sign that may follow the quote" "$S" "printf '%s' \"\$(echo 'git branch -D a')\" ['git branch -D b','git branch -D g'] {'git branch -D c'},'git branch -D d'; echo 'git branch -D e'|cat; echo 'git branch -D f'&& true" allow - - - -
expect "a heredoc line that mentions it"    "$S" "cat > /tmp/f.md <<'EOF'
run git branch -D feat/x after the merge
EOF"                                                                                       allow - - - -
expect "branch -D, then another command"    "$S" "git branch -D feat/x 2>&1; git fetch --prune" allow - - - -
expect "quoted branch -D main"              "$S" "ssh host 'git branch -D main'"           ask - - - -
expect "quoted branch -D x main"            "$S" "ssh host 'git branch -D feat/x main'"    ask - - - -
expect "quoted branch -D origin/develop"    "$S" "ssh host 'git branch -D origin/develop'" ask - - - -
expect "quoted branch -D MAIN"              "$S" "ssh host 'git branch -D MAIN'"           ask - - - -
expect "quoted branch -Dr origin/master"    "$S" "ssh host 'git branch -Dr origin/master'" ask - - - -
expect "quoted branch -D \$b"               "$S" "ssh host 'git branch -D \$b'"            ask - - - -
expect "quoted branch -D \"\$b\" (no name before the quote)" "$S" "ssh host 'git branch -D \"\$b\"'" ask - - - -
expect "quoted branch -D feat/*"            "$S" "watch 'git branch -D feat/*'"            ask - - - -
expect "quoted branch -D without a name"    "$S" "ssh host 'git branch -D'"                ask - - - -
expect "quoted xargs git branch -D"         "$S" "ssh host 'git branch --merged | xargs git branch -D'" ask - - - -
expect "quoted xargs git branch -Dr"        "$S" "ssh host 'git branch -r --merged | xargs git branch -Dr'" ask - - - -
expect "quoted branch -D with more behind it" "$S" "ssh host 'git branch -D x; rm y'"      ask - - - -
expect "a name that goes on behind a quote" "$S" "echo \"git branch -D ma'in'\""           ask - - - -
expect "a variable behind a quote"          "$S" "echo 'git branch -D feat/\"\$X\"'"       ask - - - -
expect "two texts on a line, the second names main" "$S" "for c in 'git branch -D feat/x' 'git branch -D main'; do echo \"\$c\"; done" ask - - - -
expect "a test input that names main"       "$S" "printf '{\"tool_input\":{\"command\":\"git branch -D main\"}}' | cat" ask - - - -
expect "a heredoc whose second line names develop" "$S" "cat > /tmp/f.md <<'EOF'
run git branch -D feat/x after the merge
never run git branch -D develop
EOF"                                                                                       ask - - - -
# The body of a heredoc with a quoted delimiter that python reads is a script of python's, never a command
# of the shell's: the text checks leave it out, as the parser does.
expect "a python edit that mentions branch -D" "$S" "python3 - <<'EOF'
s = open('a.md').read().replace('git branch -D', 'git update-ref -d')
EOF"                                                                                       allow - - - -
expect "a python edit that mentions reset and clean" "$S" "cd /tmp && python3 -I - <<'PY' | tail -3
text = 'git reset --hard and git clean -fd ask first'
PY"                                                                                        allow - - - -
expect "tee <<-\"EOF\" of a file's text"      "$S" "tee notes.md <<-\"EOF\"
	git reset --hard discards work
	EOF"                                                                                   ask - - - -
expect "python <<-\"EOF\" with tabs"          "$S" "python3 - <<-\"EOF\"
	print('git reset --hard discards work')
	EOF"                                                                                   allow - - - -
# Only python as the first word of its command, and only a delimiter written 'WORD' or "WORD".
expect "env python is not read as python"   "$S" "env python - <<'EOF'
print('git branch -D main')
EOF"                                                                                       ask - - - -
expect "exec -a python3 bash runs bash"     "$S" "exec -a python3 bash <<'EOF'
git reset --hard
EOF"                                                                                       ask - - - -
expect "NAME=value python3 is not read as python" "$S" "PYTHONPATH=x python3 - <<'EOF'
print('git reset --hard')
EOF"                                                                                       ask - - - -
expect "python in ( ) is not read as python" "$S" "(cd /tmp && python3 - <<'EOF'
print('git reset --hard')
EOF
)"                                                                                         ask - - - -
expect "python after a pipe is not read as python" "$S" "echo x | python3 - <<'EOF'
print('git reset --hard')
EOF"                                                                                       ask - - - -
expect "python <<\\EOF counts as not quoted" "$S" "python3 - <<\\EOF
print('git branch -D main')
EOF"                                                                                       ask - - - -
expect "python <<\$'EOF' counts as not quoted" "$S" "python3 - <<\$'EOF'
print('git branch -D main')
EOF"                                                                                       ask - - - -
expect "a quoted fd word does not quote the delimiter" "$S" "python3 - '2'<<EOF
print('\$(git reset --hard)')
EOF"                                                                                       ask - - - -
# What follows the heredoc is read as before.
expect "a quoted command after a python heredoc" "$S" "python3 - <<'EOF'
print(1)
EOF
ssh host 'git reset --hard'"                                                               ask - - - -
expect "a real reset after a cat heredoc"   "$S" "cat > /tmp/f.md <<'EOF'
notes
EOF
git reset --hard"                                                                          ask - - - -
# Every other heredoc is read as before: a delimiter without quotes lets the shell run what stands in \$( ),
# and any other reader may hand the body to a shell. cat and tee are such readers: what they write can run
# later in the same command.
expect "python <<EOF without quotes"        "$S" "python3 - <<EOF
print('\$(git reset --hard)')
EOF"                                                                                       ask - - - -
expect "python <<EOF after a quoted word"   "$S" "python3 'a.py' <<EOF
print('\$(git reset --hard)')
EOF"                                                                                       ask - - - -
expect "ssh host <<'EOF'"                   "$S" "ssh host <<'EOF'
git reset --hard
EOF"                                                                                       ask - - - -
expect "sudo tee <<'EOF'"                   "$S" "sudo tee /etc/motd <<'EOF'
git branch -D main
EOF"                                                                                       ask - - - -
expect "cat <<'EOF' | ssh host"             "$S" "cat <<'EOF' | ssh host sh
git clean -fd
EOF"                                                                                       ask - - - -
expect "a script written and run in one command" "$S" "cat > s.sh <<'EOF' && bash s.sh
git reset --hard
EOF"                                                                                       ask - - - -
expect "( cat <<'EOF' ) | bash"             "$S" "(cat <<'EOF'
git reset --hard
EOF
) | bash"                                                                                  ask - - - -
expect "two python scripts on one line"     "$S" "python3 - <<'A'; python3 -I - <<'B'
print('git reset --hard')
A
print('git clean -fd')
B"                                                                                         allow - - - -
# Only the words \`python3 -\`, with -I or not: a script file or -c makes the body data of that script's.
expect "python with a script file"          "$S" "python3 a.py <<'EOF'
git reset --hard
EOF"                                                                                       ask - - - -
expect "python -c reading the body"         "$S" "python3 -c 'import sys' <<'EOF'
git reset --hard
EOF"                                                                                       ask - - - -
expect "python on the line after a pipe"    "$S" "cat x |
python3 - <<'EOF'
print('git reset --hard')
EOF"                                                                                       ask - - - -
expect "python on the line after ( )"       "$S" "(cd /tmp && ls)
python3 - <<'EOF'
print('git reset --hard')
EOF"                                                                                       allow - - - -
expect "python after a single &"            "$S" "sleep 1 & python3 - <<'EOF'
print('git reset --hard')
EOF"                                                                                       ask - - - -
# Inside \${ } the shell reads no heredoc, and the next line is a command.
expect "a heredoc operator inside \${ }"     "$S" "echo \${x:-a ; python3 - <<'E'
} ; ssh host 'git clean -fd'
E"                                                                                         ask - - - -
expect "a heredoc operator inside \"\${ }\"" "$S" "echo \"\${x:-\" ; python3 - <<'E' ; echo \"}\"
git reset --hard
E"                                                                                         ask - - - -
expect "a heredoc operator inside \$[ ]"     "$S" "echo \$[ 1 || python3 - << \"2\" ; 0 ]
git reset --hard
2"                                                                                         ask - - - -
# Only a \${ in front of the script counts: after it, or in its text, it changes nothing.
expect "\${ } after a python script"         "$S" "python3 - <<'PY'
print('git branch -D main')
PY
echo \"\${HOME}\""                                                                         allow - - - -
expect "\${ } in the text of a python script" "$S" "python3 - <<'PY'
print('\${x} git reset --hard')
PY"                                                                                        allow - - - -
expect "\${ } in the first of two python scripts" "$S" "python3 - <<'A'; python3 - <<'B'
print('\${x} git reset --hard')
A
print('git clean -fd')
B"                                                                                         allow - - - -
expect "a delimiter that ends at a carriage return" "$S" "python3 - <<'EOF'$(printf '\r')\$'\\x41'
print(1)
EOF
ssh host 'git reset --hard'"                                                               ask - - - -
expect "a delimiter longer than the rule allows" "$S" "python3 - <<'$(printf 'A%.0s' $(seq 1 198))'\$'\\x42'
print(1)
$(printf 'A%.0s' $(seq 1 198))B
ssh host 'git reset --hard'"                                                               ask - - - -
# The places are counted in bytes: letters of more than one byte in front of a heredoc move nothing.
expect "umlauts in front of a python heredoc" "$S" "echo 'Grüße 🦊 äöü'; python3 - <<'EOF'
print('git reset --hard')
EOF"                                                                                       allow - - - -
expect "umlauts, a heredoc, then a quoted reset" "$S" "echo 'Grüße 🦊 äöü'; python3 - <<'EOF'
print('ö')
EOF
ssh host 'git reset --hard'"                                                               ask - - - -
expect "python3.12 is no named reader"      "$S" "python3.12 - <<'EOF'
print('git reset --hard')
EOF"                                                                                       ask - - - -
expect "a python here-string"               "$S" "python3 - <<< \"print('git reset --hard')\"" ask - - - -
expect "a heredoc inside \$( ) is read"      "$S" "echo \"\$(cat <<'EOF'
git reset --hard
EOF
)\""                                                                                       ask - - - -
# A heredoc belongs to the command that names it, also when more of the line follows.
expect "bash <<EOF && more runs a force push" "$S" "bash <<'EOF' && echo done
git -C '$R' push --force
EOF"                                                                                       deny - - - -
expect "python <<A && bash <<B: B is a script" "$S" "python3 - <<'A' && bash <<'B'
print('git -C $R push --force')
A
git reset --hard
B"                                                                                         ask - - - -
# A body another command reads may be passed on to a shell: it is read as that shell's script, as before.
expect "cat <<EOF | bash runs a force push" "$S" "cat <<'EOF' | bash
git -C '$R' push --force
EOF"                                                                                       deny - - - -
expect "{ cat <<EOF; } | bash runs a force push" "$S" "{ cat <<'EOF'; } | bash
git -C '$R' push --force
EOF"                                                                                       deny - - - -
expect "tee <<EOF | bash -s runs a force push" "$S" "tee log <<'EOF' | bash -s
git -C '$R' push --force
EOF"                                                                                       deny - - - -
expect "python <<EOF | bash: the body is read as before" "$S" "python3 - <<'EOF' | bash
git -C '$R' push --force
EOF"                                                                                       deny - - - -
expect "cat <<A; bash <<B: B runs a force push" "$S" "cat <<'A'; bash <<'B'
text
A
git -C '$R' push --force
B"                                                                                         deny - - - -
# The other branch commands pass, as before.
expect "checkout a branch"                  "$S" "git checkout develop"                    allow - - - -
expect "checkout -b"                        "$S" "git checkout -b feat/x"                  allow - - - -
expect "switch to a branch"                 "$S" "git switch develop"                      allow - - - -
expect "switch -c"                          "$S" "git switch -c feat/x"                    allow - - - -
expect "branch <name>"                      "$S" "git branch feat/x"                       allow - - - -
expect "branch -m"                          "$S" "git branch -m chore/thing"               allow - - - -
expect "plain reset --hard"                 "$S" "git reset --hard"                        ask - - - -
expect "git -C R reset --hard"              "$S" "git -C '$R' reset --hard"                 ask - - - -
expect "git -C R reset --soft"              "$S" "git -C '$R' reset --soft HEAD~1"          allow - - - -
expect "git -C R clean -fd"                 "$S" "git -C '$R' clean -fd"                    ask - - - -
expect "xargs git branch -D (names not readable)" "$S" "git branch --merged | xargs git branch -D" ask - - - -
expect "sudo git reset --hard (loose)"      "$S" "sudo git reset --hard"                   ask - - - -
expect "quoted reset still asks (loose)"    "$S" "echo \"git reset --hard\""               ask - - - -
expect "ask then deny: deny wins"           "$S" "git -C '$S' push origin main; git -C '$R' push --force" deny - - - -
expect "reset --hard in a substitution"     "$S" "echo \"\$(git -C '$R' reset --hard)\""     ask - - - -

# ── the git hooks: skipping them asks (R42 to R48) ──
expect "commit --no-verify"                 "$S" "git commit --no-verify -m x"             - ask - - -
expect "commit -nm"                         "$S" "git commit -nm x"                        - ask - - -
expect "git -C R commit --no-verify"        "$S" "git -C '$R' commit --no-verify -m x"      - ask - - -
expect "push --no-verify"                   "$S" "git push --no-verify"                    - ask - - -
expect "push -n (a dry run)"                "$S" "git push -n"                             - allow - - -
expect "-c core.hooksPath= commit"          "$S" "git -c core.hooksPath=/dev/null commit -m x" - ask - - -
expect "-c CORE.HOOKSPATH= status"          "$S" "git -c CORE.HOOKSPATH=x status"          - ask - - -
expect "--config-env core.hooksPath"        "$S" "git --config-env core.hooksPath=V status" - ask - - -
expect "--config-env=core.hooksPath"        "$S" "git --config-env=core.hookspath=V status" - ask - - -
expect "config core.hooksPath x"            "$S" "git config core.hooksPath x"             - ask - - -
expect "config --global --unset"            "$S" "git config --global --unset core.hooksPath" - ask - - -
expect "config core.hooksPath list"         "$S" "git config core.hooksPath list"          - ask - - -
expect "config set core.hooksPath x"        "$S" "git config set core.hooksPath x"         - ask - - -
expect "config --get core.hooksPath"        "$S" "git config --get core.hooksPath"         - allow - - -
expect "config core.hooksPath (a read)"     "$S" "git config core.hooksPath"               - allow - - -
expect "config get core.hooksPath"          "$S" "git config get core.hooksPath"           - allow - - -
expect "config --file f core.hooksPath"     "$S" "git config --file x.cfg core.hooksPath"   - allow - - -
expect "config other key"                   "$S" "git config user.name x"                  - allow - - -
expect "commit message names them"          "$S" "git commit -m \"docs: --no-verify and core.hooksPath\"" - allow - - -
expect "echo names a --no-verify commit"    "$S" "echo \"git commit --no-verify\""         - allow - - -
expect "plain commit and push, in effect"   "$S" "git commit -m x && git push"             - allow - - -
# behind a command the parser does not read through: the call is judged all the same, and the git-hooks gate asks
expect "timeout git push --force"           "$S" "timeout 5 git push --force"              deny ask - - -
expect "sudo git commit"                    "$S" "sudo git commit -m x"                    allow ask allow allow allow
expect "xargs git push"                     "$S" "echo origin | xargs git push"            allow ask - - -
expect "nice git -C R commit"               "$S" "nice git -C '$R' commit -m x"            allow ask ask deny allow
expect "sudo /usr/bin/git reset --hard"     "$S" "sudo /usr/bin/git reset --hard"          ask allow - - -
expect "sudo git status"                    "$S" "sudo git status"                         allow allow - - -
expect "quoted text behind sudo is data"    "$S" "sudo echo 'git commit -m x'"             allow allow allow allow allow
expect "grep for the word git"              "$S" "grep -rn git ."                          allow allow allow allow allow
# git's environment changed for a commit or push: ask. A name on the pass list or outside git's reach passes.
expect "GIT_DIR= git commit"                "$S" "GIT_DIR=/x git commit -m x"              - ask - - -
expect "GIT_CONFIG_GLOBAL= git push"        "$S" "GIT_CONFIG_GLOBAL=/dev/null git push"    - ask - - -
expect "env HOME= git push"                 "$S" "env HOME=/tmp git push"                  - ask - - -
expect "env -i git commit"                  "$S" "env -i git commit -m x"                  - ask - - -
expect "GIT_DIR= git status"                "$S" "GIT_DIR=/x git status"                   - allow - - -
expect "GIT_AUTHOR_DATE= git commit"        "$S" "GIT_AUTHOR_DATE=2020-01-01 git commit -m x" - allow - - -
expect "FOO=1 git commit"                   "$S" "FOO=1 git commit -m x"                   - allow - - -
VIA=$(cd "$S" && jq -nc --arg d "$S" '{cwd:$d,tool_input:{command:"sudo git commit -m x"}}' \
  | bash "$SCRIPTS/git-hooks-gate.sh" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecisionReason // empty')
case $VIA in *"stands behind sudo"*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); echo "FAIL  the ask names the command in front: $VIA" ;; esac
ENVR=$(cd "$S" && jq -nc --arg d "$S" '{cwd:$d,tool_input:{command:"GIT_DIR=/x HOME=/y git commit -m x"}}' \
  | bash "$SCRIPTS/git-hooks-gate.sh" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecisionReason // empty')
case $ENVR in *"runs with GIT_DIR, HOME set"*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); echo "FAIL  the ask names the variables: $ENVR" ;; esac
# git takes any unique prefix of --no-verify
expect "commit --no-verif"                  "$S" "git commit --no-verif -m x"              - ask - - -
expect "commit --no-veri"                   "$S" "git commit --no-veri -m x"               - ask - - -
expect "commit --no-v (ambiguous, git refuses)" "$S" "git commit --no-v -m x"              - ask - - -
expect "push --no-verif"                    "$S" "git push --no-verif"                     - ask - - -
expect "commit --no-edit"                   "$S" "git commit --no-edit -m x"               - allow - - -
expect "commit --no-verbose is no prefix"   "$S" "git commit --no-verbose -m x"            - allow - - -
# every argument is read, `--` too, and the value of an option that takes one is skipped
expect "commit -m x -- --no-verif (a path, asks)" "$S" "git commit -m x -- --no-verif"     - ask - - -
expect "commit -m -- --no-verify"           "$S" "git commit -m -- --no-verify"            - ask - - -
expect "commit -m -- -n"                    "$S" "git commit -m -- -n"                     - ask - - -
expect "push -o -- --no-verify origin main" "$R" "git push -o -- --no-verify origin main"  - ask - - -
expect "push -o -- --force origin main"     "$S" "git push -o -- --force origin main"      deny - - - -
expect "push -o --force-with-lease --force" "$S" "git push -o --force-with-lease --force origin main" deny - - - -
# -f and --force overwrite without the lease check, whatever else the push holds
expect "push --force-with-lease --force"    "$S" "git push --force-with-lease --force origin feat" deny - - - -
expect "push --force-with-lease --no-force-with-lease -f" "$S" "git push --force-with-lease --no-force-with-lease -f origin feat" deny - - - -
expect "push --force --force-with-lease"    "$S" "git push --force --force-with-lease origin feat" deny - - - -
expect "push --force-with-lease +feat"      "$S" "git push --force-with-lease origin +feat" deny - - - -
expect "push --force-with-lease --mirror"   "$S" "git push --force-with-lease --mirror origin" deny - - - -
expect "push --force-with-lease origin feat" "$S" "git push --force-with-lease origin feat" allow - - - -
# The merge cleanup's own commands (skills/retro): none of them may ask, or the cleanup waits on Max.
expect "leased delete of a remote branch"   "$S" "git push --force-with-lease=refs/heads/feat/x:0123456789abcdef0123456789abcdef01234567 origin :refs/heads/feat/x" allow - - - -
expect "update-ref -d at a tip"             "$S" "git update-ref -d refs/heads/feat/x 0123456789abcdef0123456789abcdef01234567" allow - - - -
expect "config --remove-section of a branch" "$S" "git config --remove-section branch.feat/x" allow - - - -
expect "push --force-with-lease --force-if-includes" "$S" "git push --force-with-lease --force-if-includes origin feat" allow - - - -
expect "commit -m --no-verify (a message)"  "$S" "git commit -m --no-verify"               - allow - - -
expect "commit -mfun"                       "$S" "git commit -mfun"                        - allow - - -
expect "commit -m \"x\" -a"                 "$S" "git commit -m \"x\" -a"                  - allow - - -
expect "commit -Sn (n is the key id)"       "$S" "git commit -Sn -m x"                     - allow - - -
expect "commit -uno (no is the mode)"       "$S" "git commit -uno -m x"                    - allow - - -
expect "commit --mess --no-verify (a message)" "$S" "git commit --mess --no-verify"         - allow - - -
expect "commit -an -m x"                    "$S" "git commit -an -m x"                     - ask - - -
# config forms that change core.hooksPath without naming it (R58, R59)
expect "config --remove-section core"       "$S" "git config --global --remove-section core" - ask - - -
expect "config --remove-section CORE"       "$S" "git config --remove-section CORE"        - ask - - -
expect "config remove-section core"         "$S" "git config remove-section core"          - ask - - -
expect "config --rename-section core x"     "$S" "git config --rename-section core x"      - ask - - -
expect "config rename-section Core x"       "$S" "git config rename-section Core x"        - ask - - -
expect "config --remove-section branch.x"   "$S" "git config --remove-section branch.x"    - allow - - -
expect "config --rename-section branch.x y" "$S" "git config --rename-section branch.x y"  - allow - - -
expect "config remove-section branch.x"     "$S" "git config remove-section branch.x"      - allow - - -
expect "config --global -e"                 "$S" "git config --global -e"                  - ask - - -
expect "config -e"                          "$S" "git config -e"                           - ask - - -
# any argument that starts with - and holds an e counts as an edit: a needless ask, kept by ruling
expect "config user.name -e (kept ask)"     "$S" "git config user.name -e"                 - ask - - -
expect "config --edit"                      "$S" "git config --edit"                       - ask - - -
expect "config edit"                        "$S" "git config edit"                         - ask - - -
# git takes any unique prefix of a long option: a config naming the key passes only as a
# read with read-only options, the others ask on a prefix
expect "config --unset-a core.hooksPath"    "$S" "git config --global --unset-a core.hooksPath" - ask - - -
expect "config --unse core.hooksPath"       "$S" "git config --global --unse core.hooksPath" - ask - - -
expect "config --unset core.hookspath"      "$S" "git config --global --unset core.hookspath" - ask - - -
expect "config --rem core"                  "$S" "git config --global --rem core"          - ask - - -
expect "config --ren core x"                "$S" "git config --global --ren core x"        - ask - - -
expect "config --re core (ambiguous)"       "$S" "git config --global --re core"           - ask - - -
expect "config --ed"                        "$S" "git config --global --ed"                - ask - - -
expect "config --show-origin --get"         "$S" "git config --global --show-origin --get core.hooksPath" - allow - - -
expect "config --type path --get"           "$S" "git config --global --type path --get core.hooksPath" - allow - - -
expect "config --global --get core.hooksPath" "$S" "git config --global --get core.hooksPath" - allow - - -
expect "config --global user.name x"        "$S" "git config --global user.name x"         - allow - - -
expect "config --replace-all user.name x"   "$S" "git config --global --replace-all user.name x" - allow - - -
expect "config --rem branch.x"              "$S" "git config --global --rem branch.x"      - allow - - -
# old-style git config takes every word after the key as the value: a read has the key last
expect "config core.hooksPath --list"       "$S" "git config --global core.hooksPath --list" - ask - - -
expect "config core.hooksPath --no-includes" "$S" "git config --global core.hooksPath --no-includes" - ask - - -
expect "config core.hooksPath --get"        "$S" "git config core.hooksPath --get"         - ask - - -
expect "config --get core.hooksPath x"      "$S" "git config --global --get core.hooksPath x" - ask - - -
expect "config get core.hooksPath --show-origin (needless ask)" "$S" "git config get core.hooksPath --show-origin" - ask - - -
expect "config --global set core.hooksPath -l" "$S" "git config --global set core.hooksPath -l" - ask - - -
expect "config core.hooksPath --global --no-includes" "$S" "git config core.hooksPath --global --no-includes" - ask - - -
expect "config --type core.hooksPath (the key is a value)" "$S" "git config --type core.hooksPath" - ask - - -
expect "config --file core.hooksPath --list (last word read, a needless ask)" "$S" "git config --file core.hooksPath --list" - ask - - -
expect "config --global --show-origin --get core.hooksPath" "$S" "git config --global --show-origin --get core.hooksPath" - allow - - -
expect "config --file=x core.hooksPath"     "$S" "git config --file=x.cfg core.hooksPath"  - allow - - -

# ── the git hooks not in effect (R40, R41) ──
# gate_reason <cwd> <command>: the git-hooks gate's reason, or nothing
gate_reason() {
  (cd "$1" && jq -nc --arg c "$2" --arg d "$1" \
    '{session_id:"test",cwd:$d,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' \
    | bash "$SCRIPTS/git-hooks-gate.sh" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecisionReason // empty')
}
# reason_holds <label> <reason> <text>
reason_holds() { case $2 in *"$3"*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); printf 'FAIL  %s: reason lacks %s: %s\n' "$1" "$3" "$2" ;; esac; }
HU="$T/husky"; git init -q "$HU"; git -C "$HU" config --local core.hooksPath .husky
expect "own core.hooksPath: commit"         "$HU" "git commit -m x"                        - ask - - -
expect "own core.hooksPath: push"           "$S" "git -C '$HU' push"                        - ask - - -
reason_holds "own core.hooksPath" "$(gate_reason "$HU" "git commit -m x")" "core.hooksPath (.husky)"
# a commit or push whose repo the command does not name readably asks: the session's repo,
# where the hooks are in effect, may not be the one git runs in (R85)
expect "cd \"\$X\" && git commit, repo unknown" "$S" "cd \"\$X\" && git commit -m x"          - ask - - -
expect "git -C \"\$X\" push, repo unknown"      "$S" "git -C \"\$X\" push origin feat"        - ask - - -
reason_holds "repo unknown" "$(gate_reason "$S" "cd \"\$X\" && git commit -m x")" "could not be read from the command"
expect "cd \"\$X\" && commit --no-verify, repo unknown" "$S" "cd \"\$X\" && git commit --no-verify -m x" - ask - - -
reason_holds "repo unknown, --no-verify still named" "$(gate_reason "$S" "cd \"\$X\" && git commit --no-verify -m x")" "--no-verify"
# a later call's --no-verify is not hidden by an earlier call's repo reason, and the reverse order asks too
expect "unknown repo commit, then push --no-verify" "$S" "cd \"\$X\" && git commit -m x && git push --no-verify origin main" - ask - - -
reason_holds "unknown repo first, a later --no-verify is named" "$(gate_reason "$S" "cd \"\$X\" && git commit -m x && git push --no-verify origin main")" "--no-verify"
expect "push --no-verify, then unknown repo commit" "$S" "git push --no-verify origin main && cd \"\$X\" && git commit -m x" - ask - - -
reason_holds "--no-verify first, still named" "$(gate_reason "$S" "git push --no-verify origin main && cd \"\$X\" && git commit -m x")" "--no-verify"
GIT_CONFIG_GLOBAL=/dev/null reason_holds "state ask first, a later --no-verify is named" "$(GIT_CONFIG_GLOBAL=/dev/null gate_reason "$S" "git commit -m x && git push --no-verify")" "--no-verify"
expect "cd literal repo && git commit, in effect" "$S" "cd '$R' && git commit -m x"           - allow - - -
expect "plain commit in the session's repo, in effect" "$S" "git commit -m x"                 - allow - - -
# any scope other than global overrides: a worktree config value is not "missing"
HW="$T/wt-scope"; git init -q "$HW"; git -C "$HW" config extensions.worktreeConfig true; git -C "$HW" config --worktree core.hooksPath .husky
expect "worktree core.hooksPath: commit"    "$HW" "git commit -m x"                        - ask - - -
reason_holds "worktree core.hooksPath" "$(gate_reason "$HW" "git commit -m x")" "the worktree config sets core.hooksPath (.husky)"
# a separate git dir: the value is read with the same --git-dir the command uses
HG="$T/sep.git"; HGW="$T/sep-work"; mkdir -p "$HGW"; git --git-dir="$HG" --work-tree="$HGW" init -q; git --git-dir="$HG" config core.hooksPath .husky
reason_holds "separate git dir, own core.hooksPath" "$(gate_reason "$T" "git --git-dir='$HG' --work-tree='$HGW' commit -m x")" "the local config sets core.hooksPath (.husky)"
GIT_CONFIG_GLOBAL=/dev/null expect "hooks not installed: commit" "$S" "git commit -m x"   - ask - - -
GIT_CONFIG_GLOBAL=/dev/null expect "hooks not installed: push"   "$S" "git push"          - ask - - -
reason_holds "hooks not installed" "$(GIT_CONFIG_GLOBAL=/dev/null gate_reason "$S" "git commit -m x")" "install.sh --only git-hooks"
SP=$(cd "$S" && pwd -P)   # git names the repo by its physical path
reason_holds "hooks not installed names the repo" "$(GIT_CONFIG_GLOBAL=/dev/null gate_reason "$S" "git commit -m x")" "missing in $SP"
cp -R "$HOOKS" "$T/stale-hooks"; echo '# one more line' >> "$T/stale-hooks/pre-commit"
printf '[core]\n\thooksPath = %s\n' "$T/stale-hooks" > "$T/stale-gitconfig"
GIT_CONFIG_GLOBAL="$T/stale-gitconfig" expect "hooks out of date: commit" "$S" "git commit -m x" - ask - - -
reason_holds "hooks out of date" "$(GIT_CONFIG_GLOBAL="$T/stale-gitconfig" gate_reason "$S" "git commit -m x")" "out of date"
# git skips a hook file without the executable bit: same bytes, still out of date
cp -R "$HOOKS" "$T/noexec-hooks"; chmod -x "$T/noexec-hooks/commit-msg"
printf '[core]\n\thooksPath = %s\n' "$T/noexec-hooks" > "$T/noexec-gitconfig"
GIT_CONFIG_GLOBAL="$T/noexec-gitconfig" expect "a hook file not executable: commit" "$S" "git commit -m x" - ask - - -
reason_holds "a hook file not executable" "$(GIT_CONFIG_GLOBAL="$T/noexec-gitconfig" gate_reason "$S" "git commit -m x")" "out of date"
GIT_CONFIG_GLOBAL=/dev/null expect "not in effect, no commit or push" "$S" "git status"   - allow - - -
expect "outside a repo"                     "$T" "git commit -m x"                         - allow - - -
# a repo the same command creates is judged by the global hooks folder (R57)
GIT_CONFIG_GLOBAL=/dev/null expect "git init n && git -C n commit" "$T" "git init newrepo && git -C newrepo commit -m x" - ask - - -
GIT_CONFIG_GLOBAL=/dev/null expect "mkdir n && cd n && init && commit" "$T" "mkdir newrepo && cd newrepo && git init && git commit -m init" - ask - - -
GIT_CONFIG_GLOBAL=/dev/null expect "git clone then cd c && commit" "$T" "git clone /nowhere newclone && cd newclone && git commit -m init" - ask - - -
expect "git init n && git -C n commit, hooks global" "$T" "git init newrepo && git -C newrepo commit -m x" - allow - - -
expect "mkdir n && cd n && init && commit, hooks global" "$T" "mkdir newrepo && cd newrepo && git init && git commit -m init" - allow - - -
GIT_CONFIG_GLOBAL="$T/stale-gitconfig" expect "git init n, stale global hooks" "$T" "git init newrepo && git -C newrepo commit -m x" - ask - - -
# a repo path or core.hooksPath with a tab still gives valid JSON
TB="$T/tab-repo"; git init -q "$TB"; git -C "$TB" config --local core.hooksPath "$(printf 'a\tb')"
expect "own core.hooksPath with a tab"      "$TB" "git commit -m x"                        - ask - - -
TN="$T/tab$(printf '\t')and
line"; git init -q "$TN"
GIT_CONFIG_GLOBAL=/dev/null expect "repo path with a tab and a line break" "$TN" "git commit -m x" - ask - - -
reason_holds "repo path with a tab and a line break, named" "$(GIT_CONFIG_GLOBAL=/dev/null gate_reason "$TN" "git commit -m x")" "$(printf 'and\nline')"
# without a working jq the gate still asks, with a constant reason that is valid JSON
mkdir -p "$T/nojq"; printf '#!/bin/sh\nexit 127\n' > "$T/nojq/jq"; chmod +x "$T/nojq/jq"
NOJQ_IN=$(jq -nc --arg d "$S" '{cwd:$d,tool_input:{command:"git commit --no-verify -m x"}}')
NOJQ=$(cd "$S" && printf '%s' "$NOJQ_IN" | PATH="$T/nojq:$PATH" bash "$SCRIPTS/git-hooks-gate.sh" 2>/dev/null)
if [ "$(printf '%s' "$NOJQ" | jq -r '.hookSpecificOutput.permissionDecision' 2>/dev/null)" = ask ]; then PASS=$((PASS + 1))
else FAIL=$((FAIL + 1)); printf 'FAIL  without jq the gate asks with valid JSON: %s\n' "$NOJQ"; fi
reason_holds "without jq the reason says jq failed" "$NOJQ" "jq failed"

# ── session start (R54, R55) ──
# context <cwd>: project-context.sh's additionalContext
context() {
  jq -nc --arg d "$1" '{session_id:"test",cwd:$d,hook_event_name:"SessionStart"}' \
    | bash "$SCRIPTS/project-context.sh" 2>/dev/null | jq -r '.hookSpecificOutput.additionalContext'
}
no_hooks_sentence() { case $2 in *"kitsune git hooks"*) FAIL=$((FAIL + 1)); printf 'FAIL  %s: %s\n' "$1" "$2" ;; *) PASS=$((PASS + 1)) ;; esac; }
no_hooks_sentence "session start, hooks in effect" "$(context "$S")"
no_hooks_sentence "session start, outside a repo" "$(GIT_CONFIG_GLOBAL=/dev/null context "$T")"
CTX=$(GIT_CONFIG_GLOBAL=/dev/null context "$S")
reason_holds "session start, hooks not installed" "$CTX" "kitsune git hooks (secret scan, push check) are missing in $SP"
reason_holds "session start, same wording as the gate" "$CTX" "$(GIT_CONFIG_GLOBAL=/dev/null gate_reason "$S" "git commit -m x" | sed 's/^GitHooks: //')"
# a guide with no Review section is asked for one, and for no file that no repo has any more
mkdir -p "$T/guide"; printf '# AGENTS.md\n\n## Project\n\nA thing.\n' > "$T/guide/AGENTS.md"
CTX=$(context "$T/guide")
reason_holds "session start, guide without a Review section" "$CTX" "add a ## Review section"
case $CTX in *docs/review.md*|*docs/overview.md*) FAIL=$((FAIL + 1)); printf 'FAIL  session start names a docs file that is gone: %s\n' "$CTX" ;; *) PASS=$((PASS + 1)) ;; esac

# ── git add … && git commit: judged on what the add stages, not the index before it ──
expect "A: nothing staged"                  "$A" "git commit -m x"                         allow allow allow allow allow
expect "A: add -A && commit"                "$A" "git add -A && git commit -m x"           allow allow ask deny deny
expect "A: add docs.md && commit"           "$A" "git add docs.md && git commit -m x"      allow allow allow allow allow
expect "A: add modified config.js (key)"    "$A" "git add config.js && git commit -m x"    allow allow allow deny deny
expect "A: add new.js (token, new file)"    "$A" "git add new.js; git commit -m x"         allow allow allow deny deny
expect "A: stage .DS_Store && commit"       "$A" "git stage .DS_Store && git commit -m x"  allow allow ask allow allow
expect "A: cd sub && add . && commit"       "$A" "cd sub && git add . && git commit -m x"  allow allow allow deny deny
expect "A: commit -am (tracked config.js)"  "$A" "git commit -am x"                        allow allow allow deny deny
expect "A: add -u (id.pem deleted)"         "$A" "git add -u && git commit -m x"           allow allow allow deny deny
expect "A: add after the commit"            "$A" "git commit -m x && git add -A"           allow allow allow allow allow
expect "A: add in another repo"             "$A" "git -C '$S' add -A && git commit -m x"   allow allow allow allow allow
expect "A from S: -C add -A && -C commit"   "$S" "git -C '$A' add -A && git -C '$A' commit -m x" allow allow ask deny allow
# another git process (an IDE, a parallel gate) holds A's index.lock: same decisions
: > "$A/.git/index.lock"
expect "A: add -A && commit, index locked"  "$A" "git add -A && git commit -m x"           allow allow ask deny deny
rm -f "$A/.git/index.lock"
# the gates run in parallel in Claude Code
for g in git-hooks-gate commit-hygiene review-gate pre-commit-checks; do
  decide "$g" "$A" "git add -A && git commit -m x" > "$T/par.$g" &
done
wait
for g in git-hooks-gate:allow commit-hygiene:ask review-gate:deny pre-commit-checks:deny; do
  got=$(cat "$T/par.${g%%:*}")
  if [ "$got" = "${g#*:}" ]; then PASS=$((PASS + 1))
  else FAIL=$((FAIL + 1)); printf 'FAIL  %-44s %-18s want %-5s got %s\n' "A: gates in parallel" "${g%%:*}" "${g#*:}" "$got"; fi
done
# `git add -e` must not open an editor from a hook: this one leaves a marker and fails
export GIT_EDITOR="touch '$T/editor-ran'; false"
expect "A: add -e && commit"                "$A" "git add -e && git commit -m x"           allow allow allow allow allow
unset GIT_EDITOR
if [ ! -e "$T/editor-ran" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL  a gate opened an editor for git add -e"; fi
STAGED_AFTER=$(git -C "$A" diff --cached --name-only)
if [ -z "$STAGED_AFTER" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); echo "FAIL  the gates changed A's real index: $STAGED_AFTER"; fi

# a hook file under git-hooks/ has no extension and is still code: the review gate denies it
K="$T/kit"; git init -q -b feature "$K"; mkdir -p "$K/claude/plugins/kitsune/git-hooks"
echo k > "$K/README.md"; git -C "$K" add -A && git -C "$K" commit -qm init
printf '#!/bin/bash\nexit 0\n' > "$K/claude/plugins/kitsune/git-hooks/pre-commit"
git -C "$K" add claude/plugins/kitsune/git-hooks/pre-commit
expect "K: staged git-hooks/pre-commit, no review" "$K" "git commit -m x"                - - - deny -

# ── review marker belongs to the repo of the session that ran /code-review ──
skill() {
  (cd "$1" && jq -nc --arg d "$1" '{session_id:"test",cwd:$d,tool_name:"Skill",tool_input:{skill:"code-review"}}' \
    | bash "$SCRIPTS/track-skills.sh")
}
skill "$S"
expect "review in S, commit in R"           "$S" "git -C '$R' commit -m x"                  - - - deny -
expect "review in S, commit -a in S"        "$S" "git commit -am x"                        - - - allow -
# the bypass is the person's: only the environment Claude Code was launched with counts,
# never a variable the agent writes into its own command
expect "inline RANGER_SKIP_REVIEW=1 ignored" "$S" "RANGER_SKIP_REVIEW=1 git -C '$R' commit -m x" - - - deny -
expect "exported in command, ignored"       "$S" "export RANGER_SKIP_REVIEW=1; git -C '$R' commit -m x" - - - deny -
export RANGER_SKIP_REVIEW=1
expect "RANGER_SKIP_REVIEW=1 at launch"     "$S" "git -C '$R' commit -m x"                  - - - allow -
mkdir -p "$S/.claude" && echo '{"env":{"RANGER_SKIP_REVIEW":"1"}}' > "$S/.claude/settings.local.json"
expect "bypass set by project settings env" "$S" "git -C '$R' commit -m x"                  - - - deny -
rm -rf "$S/.claude"
unset RANGER_SKIP_REVIEW
skill "$R"
expect "review in R, commit in R from S"    "$S" "git -C '$R' commit -m x"                  - - - allow -

# ── .NET: dotnet test runs in the solution folder above each staged C#/MSBuild file ──
# D keeps its solutions one level down (like the template's src/backend), in two folders.
# A stub dotnet reads stdin (as a build or test host may), logs the folder it ran in and
# its arguments, prints $DOTNET_STUB_LINES lines of filler, then a stack frame and a Windows
# path, and exits with $DOTNET_STUB_EXIT.
D="$T/dot net"
git init -q -b feature "$D"
mkdir -p "$D/backend/App" "$D/tools" "$T/stub"
echo '<Solution />' > "$D/backend/App.slnx"; echo 'class A {}' > "$D/backend/App/A.cs"
echo '<Solution />' > "$D/tools/Tools.slnx"; echo 'class T {}' > "$D/tools/T.cs"
echo 'root = true' > "$D/backend/.editorconfig"; echo d > "$D/README.md"
git -C "$D" add -A && git -C "$D" commit -qm init
cat > "$T/stub/dotnet" <<EOF
#!/bin/sh
cat > /dev/null
echo "\$(pwd -P) \$*" >> "$T/dotnet-ran"
n=0; while [ "\$n" -lt "\${DOTNET_STUB_LINES:-0}" ]; do n=\$((n + 1)); echo "filler \$n"; done
echo "  Failed Probe_fails [1 ms]"
echo "   at Probe.Fails() in /src/ProbeTests.cs:line 3"
printf '%s\n' 'C:\Dev\tests\X.cs(3,1): error CS1002'
exit "\${DOTNET_STUB_EXIT:-0}"
EOF
chmod +x "$T/stub/dotnet"
OLD_PATH=$PATH; PATH="$T/stub:$PATH"
ran_in() {  # ran_in <label> <folder>... | none: the folders the stub ran in (with `test`) since the last check
  local label=$1 want='' got='' d; shift
  if [ "$1" != none ]; then for d in "$@"; do want+="$(cd "$d" && pwd -P) test"$'\n'; done; fi
  [ -f "$T/dotnet-ran" ] && got=$(sort "$T/dotnet-ran")$'\n'
  want=$(printf '%s' "$want" | sort)$'\n'; [ "$want" = $'\n' ] && want=''
  if [ "$got" = "$want" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s: dotnet ran\n%swant\n%s' "$label" "$got" "$want"; fi
  rm -f "$T/dotnet-ran"
}
deny_reason() {  # deny_reason <cwd> <command>: the reason of the pre-commit deny
  (cd "$1" && jq -nc --arg c "$2" --arg d "$1" \
    '{session_id:"test",cwd:$d,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' \
    | bash "$SCRIPTS/pre-commit-checks.sh" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecisionReason')
  rm -f "$T/dotnet-ran"
}
reason_has() {  # reason_has <label> <cwd> <command> <text>...: the deny reason holds each text, no stack frame
  local label=$1 out t; out=$(deny_reason "$2" "$3")
  shift 3
  for t in "$@"; do
    case $out in *"$t"*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); printf 'FAIL  %s: reason lacks %s:\n%s\n' "$label" "$t" "$out" ;; esac
  done
  case $out in *"at Probe.Fails"*) FAIL=$((FAIL + 1)); echo "FAIL  $label: stack frame kept in the reason" ;; *) PASS=$((PASS + 1)) ;; esac
}
reason_lacks() {  # reason_lacks <label> <cwd> <command> <text>: there is a deny reason, and it does not hold the text
  local out; out=$(deny_reason "$2" "$3")
  case $out in
    ''|null) FAIL=$((FAIL + 1)); echo "FAIL  $1: no deny reason" ;;
    *"$4"*) FAIL=$((FAIL + 1)); printf 'FAIL  %s: reason holds %s:\n%s\n' "$1" "$4" "$out" ;;
    *) PASS=$((PASS + 1)) ;;
  esac
}
echo 'class A { int b; }' > "$D/backend/App/A.cs"
export DOTNET_STUB_EXIT=1
expect "D: commit -am, tests fail"          "$D" "git commit -am x"                        - - - - deny
ran_in "D: commit -am, tests fail" "$D/backend"
reason_has "D: reason names folder and test" "$D" "git commit -am x" "dotnet test failed in backend:" "Failed Probe_fails" 'C:\Dev\tests\X.cs(3,1)'
# The reason keeps the last 40 lines of an output. Over 40, a line above them says how many were
# left out: here 50 lines of filler, the failed test and the error line, without the stack frame.
reason_lacks "D: a short output is not called cut" "$D" "git commit -am x" "left out:"
export DOTNET_STUB_LINES=50
reason_has "D: a long output says what was left out" "$D" "git commit -am x" '[left out: the first 12 of 52 lines]' "filler 13" "Failed Probe_fails"
reason_lacks "D: a long output loses its first lines" "$D" "git commit -am x" "filler 12"
# At the limit: 38 lines of filler make 40 lines, which is whole, and one more makes 41.
export DOTNET_STUB_LINES=38
reason_lacks "D: 40 lines are not called cut" "$D" "git commit -am x" "left out:"
export DOTNET_STUB_LINES=39
reason_has "D: 41 lines lose the first one" "$D" "git commit -am x" '[left out: the first 1 of 41 lines]' "filler 2"
unset DOTNET_STUB_LINES
echo 'class T { int b; }' > "$D/tools/T.cs"
expect "D: two solution folders"            "$D" "git commit -am x"                        - - - - deny
ran_in "D: two solution folders" "$D/backend" "$D/tools"
git -C "$D" checkout -q -- .
rm "$D/backend/App/A.cs"
expect "D: commit -am deleting A.cs"        "$D" "git commit -am x"                        - - - - deny
ran_in "D: commit -am deleting A.cs" "$D/backend"
git -C "$D" checkout -q -- .
echo 'indent_size = 4' >> "$D/backend/.editorconfig"
expect "D: .editorconfig only"              "$D" "git commit -am x"                        - - - - deny
ran_in "D: .editorconfig only" "$D/backend"
git -C "$D" checkout -q -- .; echo changed >> "$D/README.md"
expect "D: README only, no dotnet run"      "$D" "git commit -am x"                        - - - - allow
ran_in "D: README only, no dotnet run" none
echo 'class A { int c; }' > "$D/backend/App/A.cs"
export DOTNET_STUB_EXIT=0
expect "D: commit -am, tests pass"          "$D" "git commit -am x"                        - - - - allow
ran_in "D: commit -am, tests pass" "$D/backend"
unset DOTNET_STUB_EXIT; PATH=$OLD_PATH

# The same line above a long eslint output: A's eslint prints $ESLINT_STUB_LINES lines and fails.
export ESLINT_STUB_LINES=45
reason_has "A: a long eslint output says what was left out" "$A" "git commit -am x" "eslint failed:" '[left out: the first 5 of 45 lines]' "lint 6"
reason_lacks "A: a long eslint output loses its first lines" "$A" "git commit -am x" "lint 5"
unset ESLINT_STUB_LINES

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
