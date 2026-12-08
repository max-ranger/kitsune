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
printf '#!/bin/sh\nexit 1\n' > "$A/node_modules/.bin/eslint"; chmod +x "$A/node_modules/.bin/eslint"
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
expect "plain branch -D"                    "$S" "git branch -D x"                         ask - - - -
expect "git -C R branch -D"                 "$S" "git -C '$R' branch -D x"                  ask - - - -
expect "git -C R branch --delete --force"   "$S" "git -C '$R' branch --delete --force x"    ask - - - -
expect "git -C R branch -d"                 "$S" "git -C '$R' branch -d x"                  allow - - - -
expect "plain reset --hard"                 "$S" "git reset --hard"                        ask - - - -
expect "git -C R reset --hard"              "$S" "git -C '$R' reset --hard"                 ask - - - -
expect "git -C R reset --soft"              "$S" "git -C '$R' reset --soft HEAD~1"          allow - - - -
expect "git -C R clean -fd"                 "$S" "git -C '$R' clean -fd"                    ask - - - -
expect "xargs git branch -D (loose match)"  "$S" "git branch --merged | xargs git branch -D" ask - - - -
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
expect "push --force-with-lease --force-if-includes" "$S" "git push --force-with-lease --force-if-includes origin feat" allow - - - -
expect "commit -m --no-verify (a message)"  "$S" "git commit -m --no-verify"               - allow - - -
expect "commit -mfun"                       "$S" "git commit -mfun"                        - allow - - -
expect "commit -m \"x\" -a"                 "$S" "git commit -m \"x\" -a"                  - allow - - -
expect "commit -Sn (n is the key id)"       "$S" "git commit -Sn -m x"                     - allow - - -
expect "commit -uno (no is the mode)"       "$S" "git commit -uno -m x"                    - allow - - -
expect "commit --mess --no-verify (a message)" "$S" "git commit --mess --no-verify"         - allow - - -
expect "commit -an -m x"                    "$S" "git commit -an -m x"                     - ask - - -
# config forms that change core.hooksPath without naming it (the native git hooks spec, now in the brain)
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

# ── a git call behind a wrapper or an environment change (git-gates-wrapped-calls) ──
# Above the review marker section on purpose: from there on $R counts as reviewed.
# nv <label> <cwd> <command>: the git-hooks gate asks and names --no-verify
nv() { expect "$1" "$2" "$3" - ask - - -; reason_holds "$1" "$(gate_reason "$2" "$3")" "--no-verify"; }
# via_ask <label> <cwd> <command> <text>: the git-hooks gate asks and its reason holds the text
via_ask() { expect "$1" "$2" "$3" - ask - - -; reason_holds "$1" "$(gate_reason "$2" "$3")" "$4"; }
# no_reason <label> <cwd> <command>: the git-hooks gate stays silent
no_reason() { local r; r=$(gate_reason "$2" "$3"); if [ -z "$r" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s: want no reason, got: %s\n' "$1" "$r"; fi; }
# wrappers read exactly (R1 to R6)
nv       "R1 timeout 60 commit --no-verify"     "$S" "timeout 60 git commit --no-verify -m x"
s_commit "R1 timeout 60 commit"                 "$S" "timeout 60 git commit -m x"
nv       "R1 gtimeout 60 commit -n"             "$S" "gtimeout 60 git commit -n -m x"
no_reason "R1 gtimeout 60 commit"               "$S" "gtimeout 60 git commit -m x"
expect   "R2 timeout -k 5 -s KILL push --force" "$S" "timeout -k 5 -s KILL 60 git push --force" deny - - - -
expect   "R2 timeout long options push --force" "$S" "timeout --kill-after=5 --signal=TERM --preserve-status -v 1.5m git push --force" deny - - - -
expect   "R2 timeout spaced long options"       "$S" "timeout -f --foreground -p --verbose --signal KILL --kill-after 1 2h git push --force" deny - - - -
nv       "R2 timeout -k5 -sKILL 90s commit -n"  "$S" "timeout -k5 -sKILL 90s git commit -n -m x"
nv       "R2 timeout 5d commit -n"              "$S" "timeout 5d git commit -n -m x"
r_commit "R2 timeout 60 git -C R commit"        "$S" "timeout 60 git -C '$R' commit -m x"
nv       "R3 nice commit -n"                    "$S" "nice git commit -n -m x"
nv       "R3 nice -n 10 commit -n"              "$S" "nice -n 10 git commit -n -m x"
nv       "R3 nice -n10 commit -n"               "$S" "nice -n10 git commit -n -m x"
nv       "R3 nice --adjustment 5 commit -n"     "$S" "nice --adjustment 5 git commit -n -m x"
nv       "R3 nice --adjustment=5 commit -n"     "$S" "nice --adjustment=5 git commit -n -m x"
nv       "R3 nice -10 commit -n"                "$S" "nice -10 git commit -n -m x"
s_commit "R3 nice commit"                       "$S" "nice git commit -m x"
r_commit "R3 nice -n 10 git -C R commit"        "$S" "nice -n 10 git -C '$R' commit -m x"
nv       "R4 time timeout nice commit -n"       "$S" "time timeout 5 nice git commit -n -m x"
s_commit "R4 time timeout nice commit"          "$S" "time timeout 5 nice git commit -m x"
nv       "R5 /usr/bin/env commit -n"            "$S" "/usr/bin/env git commit -n -m x"
expect   "R5 /usr/bin/timeout push --force"     "$S" "/usr/bin/timeout 5 git push --force"     deny - - - -
s_commit "R5 /usr/bin/nice commit"              "$S" "/usr/bin/nice git commit -m x"
nv       "R6 coproc commit -n"                  "$S" "coproc git commit -n -m x"
nv       "R6 function body commit -n"           "$S" "function f { git commit -n -m x; }"
no_reason "R6 coproc commit"                    "$S" "coproc git commit -m x"
no_reason "R6 function body commit"             "$S" "function f { git commit -m x; }"
# a wrapper outside its grammar is unread (R7, R8)
via_ask  "R7 timeout --weird"                   "$S" "timeout --weird 60 git commit -m x"      "behind timeout"
via_ask  "R7 timeout without a duration"        "$S" "timeout git commit -m x"                 "behind timeout"
via_ask  "R7 nice --weird"                      "$S" "nice --weird git commit -m x"            "behind nice"
via_ask  "R7 nice -n without a number"          "$S" "nice -n x git commit -m x"               "behind nice"
via_ask  "R8 env -C"                            "$S" "env -C /tmp git commit -m x"             "behind env"
via_ask  "R8 env -P"                            "$S" "env -P /x git commit -m x"               "behind env"
via_ask  "R8 env --chdir="                      "$S" "env --chdir=/tmp git commit -m x"        "behind env"
no_reason "R8 env -v -0 --debug --null"         "$S" "env -v -0 --debug --null git commit -m x"
# a commit or push behind an unread command asks and names it (R9, R10)
via_ask  "R9 sudo commit"                       "$S" "sudo git commit -m x"                    "behind sudo"
via_ask  "R9 sudo -u max commit"                "$S" "sudo -u max git commit -m x"             "behind sudo"
via_ask  "R9 xargs commit"                      "$S" "xargs git commit -m x"                   "behind xargs"
via_ask  "R9 xargs -I{} commit"                 "$S" "xargs -I{} git commit -m x"              "behind xargs"
via_ask  "R9 find -exec commit"                 "$S" "find . -exec git commit -m x \\;"         "behind find"
via_ask  "R9 docker exec commit"                "$S" "docker exec c git commit -m x"           "behind docker"
via_ask  "R9 ssh host commit"                   "$S" "ssh host git commit -m x"                "behind ssh"
via_ask  "R9 stdbuf -oL commit"                 "$S" "stdbuf -oL git commit -m x"              "behind stdbuf"
via_ask  "R9 caffeinate -i commit"              "$S" "caffeinate -i git commit -m x"           "behind caffeinate"
via_ask  "R9 doas commit"                       "$S" "doas git commit -m x"                    "behind doas"
via_ask  "R9 noglob commit"                     "$S" "noglob git commit -m x"                  "behind noglob"
via_ask  "R9 a command nobody named"            "$S" "mytool --x git commit -m x"              "behind mytool"
via_ask  "R9 sudo push"                         "$S" "sudo git push origin feature"            "behind sudo"
via_ask  "R9 xargs push"                        "$S" "xargs git push origin feature"           "behind xargs"
via_ask  "R9 sudo \"git\" (quotes removed)"     "$S" "sudo \"git\" commit -m x"                "behind sudo"
via_ask  "R9 sudo \\git (escape removed)"       "$S" "sudo \\git commit -m x"                  "behind sudo"
reason_holds "R10 the reason says why"          "$(gate_reason "$S" "sudo git commit -m x")" "which the gates do not read through"
# the visible words behind an unread command are judged like a direct call (R11, R12, R13)
expect   "R11 sudo push --force"                "$S" "sudo git push --force"                   deny - - - -
expect   "R11 xargs -I{} push --force {}"       "$S" "xargs -I{} git push --force {}"          deny - - - -
expect   "R11 find -exec push --force"          "$S" "find . -exec git push --force \\;"        deny - - - -
expect   "R11 xargs -n1 push --force"           "$S" "echo x | xargs -n1 git push --force"     deny - - - -
nv       "R11 stdbuf commit --no-verify"        "$S" "stdbuf -oL git commit --no-verify -m x"
expect   "R11 sudo git -C R commit"             "$S" "sudo git -C '$R' commit -m x"             allow ask ask deny allow
expect   "R12 sudo -u git git push --force"     "$S" "sudo -u git git push --force"            deny - - - -
expect   "R13 sudo bash -c push --force"        "$S" "sudo bash -c 'git push --force'"         deny - - - -
via_ask  "R13 xargs sh -c commit"               "$S" "xargs sh -c 'git commit -m x'"           "behind xargs"
expect   "R13 sudo bash <<EOF push --force"     "$S" "sudo bash <<'EOF'
git -C '$R' push --force
EOF"                                                                                   deny - - - -
# no commit, no push, no flag: no decision (R14)
expect   "R14 sudo git status"                  "$S" "sudo git status"                         allow allow allow allow allow
expect   "R14 xargs git add"                    "$S" "xargs git add"                           allow allow allow allow allow
expect   "R14 sudo git log --oneline"           "$S" "sudo git log --oneline"                  allow allow allow allow allow
expect   "R14 brew install git"                 "$S" "brew install git"                        allow allow allow allow allow
expect   "R14 which git"                        "$S" "which git"                               allow allow allow allow allow
# data commands and quoted text stay data (R15, R16)
expect   "R15 echo git push --force"            "$S" "echo git push --force"                   allow allow - - -
expect   "R15 printf git commit --no-verify"    "$S" "printf '%s\\n' git commit --no-verify"    allow allow - - -
expect   "R15 for header"                       "$S" "for w in git push --force; do echo \$w; done" allow allow - - -
expect   "R15 select header"                    "$S" "select w in git commit --no-verify; do break; done" allow allow - - -
expect   "R16 grep \"git push --force\""        "$S" "grep -rn \"git push --force\" docs"       allow allow - - -
expect   "R16 rg 'git commit --no-verify'"      "$S" "rg 'git commit --no-verify'"             allow allow - - -
expect   "R16 ssh host 'git push --force'"      "$S" "ssh host 'git push --force'"             allow allow - - -
# a direct call's arguments are not a second call (R17)
expect   "R17 git grep git push --force"        "$S" "git grep git push --force"               allow - - - -
# env -S takes its command as one word (R18, R41)
nv       "R18 env -S 'commit --no-verify'"      "$S" "env -S 'git commit --no-verify -m x'"
expect   "R18 env -S 'push --force'"            "$S" "env -S 'git push --force'"               deny - - - -
via_ask  "R18 env -S 'commit'"                  "$S" "env -S 'git commit -m x'"                "behind env"
no_reason "R18 env -S 'git status'"             "$S" "env -S 'git status'"
nv       "R41 env -S'commit --no-verify'"       "$S" "env -S'git commit --no-verify -m x'"
via_ask  "R41 env -iS'commit'"                  "$S" "env -iS'git commit -m x'"                "behind env"
expect   "R41 env --split-string='push --force'" "$S" "env --split-string='git push --force'"  deny - - - -
# a name with a quote and a tab gives valid JSON and is shown with ? (R38)
WEIRD="'we\"ird$(printf '\t')cmd' git commit -m x"
via_ask  "R38 unread name with a quote and a tab" "$S" "$WEIRD"                                 "behind we?ird?cmd"
via_ask  "R38 env -u name with a quote"         "$S" "env -u 'a\"b' git commit -m x"           "with a?b set"
# a name with spaces is no name on the pass list, even when its words are
via_ask  "R38 env -u two pass names in one word" "$S" "env -u 'GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL' git commit -m x" "set or changed"
# environment changes (R19 to R35, R42)
for n in GIT_CONFIG_GLOBAL GIT_CONFIG_COUNT HOME XDG_CONFIG_HOME GIT_DIR GIT_INDEX_FILE BASH_ENV FOO; do
  via_ask "R19 $n= commit"                     "$S" "$n=x git commit -m x"                    "with $n set"
done
via_ask  "R19 GIT_CONFIG_GLOBAL= push from R"   "$R" "GIT_CONFIG_GLOBAL=/dev/null git push origin main" "with GIT_CONFIG_GLOBAL set"
via_ask  "R20 each name once"                   "$S" "FOO=1 FOO=2 BAR=3 git commit -m x"       "with FOO, BAR set or changed"
reason_holds "R20 the reason says why"          "$(gate_reason "$S" "FOO=1 git commit -m x")" "can change the config, the repo or the hooks git uses"
for n in GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL \
  GIT_COMMITTER_DATE GIT_EDITOR GIT_SEQUENCE_EDITOR EDITOR VISUAL GIT_PAGER PAGER GIT_TERMINAL_PROMPT \
  GIT_TRACE GIT_TRACE_PACKET GIT_TRACE_PERFORMANCE GIT_TRACE_SETUP GIT_CURL_VERBOSE GIT_OPTIONAL_LOCKS \
  GIT_MERGE_AUTOEDIT GIT_SSH GIT_SSH_COMMAND GIT_ASKPASS SSH_ASKPASS SSH_AUTH_SOCK LANG LC_ALL \
  LC_CTYPE LC_MESSAGES TZ TERM NO_COLOR; do
  expect "R21 $n= commit (pass list)"          "$S" "$n=x git commit -m x"                    - allow - - -
done
s_commit "R21 two pass names at once"           "$S" "GIT_AUTHOR_NAME=a LANG=C git commit -m x"
via_ask  "R22 FOO+= commit"                     "$S" "FOO+=1 git commit -m x"                  "with FOO set"
no_reason "R22 GIT_EDITOR+= commit"             "$S" "GIT_EDITOR+=x git commit -m x"
via_ask  "R23 env FOO= commit"                  "$S" "env FOO=1 git commit -m x"               "with FOO set"
via_ask  "R23 timeout env HOME= commit"         "$S" "timeout 5 env HOME=/tmp git commit -m x" "with HOME set"
no_reason "R23 env GIT_EDITOR= commit"          "$S" "env GIT_EDITOR=true git commit -m x"
via_ask  "R24 env -i commit"                    "$S" "env -i git commit -m x"                  "emptied by env -i"
via_ask  "R24 env - commit"                     "$S" "env - git commit -m x"                   "emptied by env -i"
via_ask  "R24 env --ignore-environment push"    "$S" "env --ignore-environment git push origin feature" "emptied by env -i"
via_ask  "R25 env -u FOO"                       "$S" "env -u FOO git commit -m x"              "with FOO set"
via_ask  "R25 env -uFOO"                        "$S" "env -uFOO git commit -m x"               "with FOO set"
via_ask  "R25 env --unset FOO"                  "$S" "env --unset FOO git commit -m x"         "with FOO set"
via_ask  "R25 env --unset=FOO"                  "$S" "env --unset=FOO git commit -m x"         "with FOO set"
no_reason "R26 env -u LC_ALL"                   "$S" "env -u LC_ALL git commit -m x"
via_ask  "R27 export FOO; commit"               "$S" "export FOO; git commit -m x"             "with FOO set"
via_ask  "R27 export FOO=1; commit"             "$S" "export FOO=1; git commit -m x"           "with FOO set"
via_ask  "R27 export FOO=1 && push"             "$S" "export FOO=1 && git push origin feature" "with FOO set"
via_ask  "R27 declare -x FOO=1; commit"         "$S" "declare -x FOO=1; git commit -m x"       "with FOO set"
via_ask  "R27 typeset -x FOO=1; commit"         "$S" "typeset -x FOO=1; git commit -m x"       "with FOO set"
via_ask  "R27 export reaches a substitution"    "$S" "export FOO=1; echo \$(git commit -m x)"  "with FOO set"
no_reason "R28 export a pass name"              "$S" "export GIT_AUTHOR_NAME=x; git commit -m x"
via_ask  "R29 export after the commit counts"   "$S" "git commit -m x; export FOO=1"           "with FOO set"
via_ask  "R29 export after the commit, &&"      "$S" "git commit -m x && export FOO=1"         "with FOO set"
no_reason "R30 export inside \$( ) ends with it" "$S" "echo \$(export FOO=1); git commit -m x"
via_ask  "R42 export inside ( ) is kept"        "$S" "(export FOO=1; make); git commit -m x"   "with FOO set"
via_ask  "R42 ( ) with a case arm"              "$S" "(export FOO=1; case \$x in a) git commit -m x ;; esac)" "with FOO set"
via_ask  "R31 HOME=/tmp; commit"                "$S" "HOME=/tmp; git commit -m x"              "with HOME set"
via_ask  "R31 unset HOME; commit"               "$S" "unset HOME; git commit -m x"             "with HOME set"
via_ask  "R31 GIT_DIR=/x; commit"               "$S" "GIT_DIR=/x; git commit -m x"             "with GIT_DIR set"
via_ask  "R31 PATH=/x:\$PATH; push"             "$S" "PATH=/x:\$PATH; git push"                "with PATH set"
via_ask  "R31 declare GIT_DIR=/x; commit"       "$S" "declare GIT_DIR=/x; git commit -m x"     "with GIT_DIR set"
via_ask  "R31 local XDG_CONFIG_HOME=/x; commit" "$S" "local XDG_CONFIG_HOME=/x; git commit -m x" "with XDG_CONFIG_HOME set"
via_ask  "R31 readonly HOME=/x; commit"         "$S" "readonly HOME=/x; git commit -m x"       "with HOME set"
no_reason "R31 GIT_EDITOR=true; commit (pass list)" "$S" "GIT_EDITOR=true; git commit -m x"
no_reason "R32 msg=x; commit"                   "$S" "msg=x; git commit -m \"\$msg\""
no_reason "R32 BRANCH=\$(…); push"              "$S" "BRANCH=\$(git branch --show-current); git push origin \"\$BRANCH\""
no_reason "R32 unset msg; commit"               "$S" "unset msg; git commit -m x"
no_reason "R32 declare msg=x; commit"           "$S" "declare msg=x; git commit -m x"
via_ask  "R33 set -a; FOO=1; commit"            "$S" "set -a; FOO=1; git commit -m x"          "under allexport"
via_ask  "R33 set -o allexport; FOO=1; commit"  "$S" "set -o allexport; FOO=1; git commit -m x" "under allexport"
via_ask  "R33 set -ea; FOO=1; commit"           "$S" "set -ea; FOO=1; git commit -m x"         "under allexport"
no_reason "R33 set -eux; FOO=1; commit"         "$S" "set -eux; FOO=1; git commit -m x"
no_reason "R33 set -o pipefail; FOO=1; commit"  "$S" "set -o pipefail; FOO=1; git commit -m x"
via_ask  "R34 FOO=1 bash -c commit"             "$S" "FOO=1 bash -c 'git commit -m x'"         "with FOO set"
via_ask  "R34 eval export lasts"                "$S" "eval 'export FOO=1'; git commit -m x"    "with FOO set"
expect   "R35 GIT_CONFIG_GLOBAL= status"        "$S" "GIT_CONFIG_GLOBAL=/dev/null git status"  allow allow allow allow allow
expect   "R35 FOO=1 git log"                    "$S" "FOO=1 git log"                           allow allow allow allow allow
# reasons and order (R36, R37)
reason_holds "R36 sudo commit --no-verify"      "$(gate_reason "$S" "sudo git commit --no-verify -m x")" "--no-verify"
reason_holds "R36 FOO=1 commit --no-verify"     "$(gate_reason "$S" "FOO=1 git commit --no-verify -m x")" "--no-verify"
reason_holds "R36 sudo commit, then push --no-verify" "$(gate_reason "$S" "sudo git commit -m x && git push --no-verify")" "--no-verify"
reason_holds "R36 push --no-verify, then FOO=1 commit" "$(gate_reason "$S" "git push --no-verify && FOO=1 git commit -m x")" "--no-verify"
reason_holds "R37 FOO=1 sudo commit"            "$(gate_reason "$S" "FOO=1 sudo git commit -m x")" "behind sudo"
# 2,000 words behind an unread command, so the unread scan reads each, then a commit (R40)
LONG="true"; for ((k = 0; k < 2000; k++)); do LONG+=" w"; done; LONG+=" && git commit -m x"
T0=$SECONDS; LONG_GOT=$(decide git-hooks-gate "$S" "$LONG"); T1=$SECONDS
if [ "$LONG_GOT" = allow ] && [ $((T1 - T0)) -le 2 ]; then PASS=$((PASS + 1))
else FAIL=$((FAIL + 1)); printf 'FAIL  R40 2,000 words then a commit: %s in %ss\n' "$LONG_GOT" "$((T1 - T0))"; fi
# words git behind an unread command (R40, R43)
LONG="sudo"; for ((k = 0; k < 2000; k++)); do LONG+=" git"; done; LONG+=" && git commit -m x"
T0=$SECONDS; LONG_GOT=$(decide git-hooks-gate "$S" "$LONG"); T1=$SECONDS
if [ "$LONG_GOT" = allow ] && [ $((T1 - T0)) -le 2 ]; then PASS=$((PASS + 1))
else FAIL=$((FAIL + 1)); printf 'FAIL  R40 sudo and 2,000 words git, then a commit: %s in %ss\n' "$LONG_GOT" "$((T1 - T0))"; fi
LONG="sudo"; for ((k = 0; k < 4000; k++)); do LONG+=" git"; done; LONG+=" && git push --force"
T0=$SECONDS; LONG_GOT=$(decide security-gate "$S" "$LONG"); T1=$SECONDS
if [ "$LONG_GOT" = deny ] && [ $((T1 - T0)) -le 2 ]; then PASS=$((PASS + 1))
else FAIL=$((FAIL + 1)); printf 'FAIL  R43 sudo and 4,000 words git, then a force push: %s in %ss\n' "$LONG_GOT" "$((T1 - T0))"; fi
expect   "R43 sudo: each word git starts a call" "$S" "sudo git commit -m x git push --force"   deny - - - -
# the string of env -S is read with the words after it (R18, R44)
expect   "R44 env -Sgit push --force"           "$S" "env -Sgit push --force"                  deny ask - - -
expect   "R44 env -iSgit push --force"          "$S" "env -iSgit push --force"                 deny ask - - -
expect   "R44 env -vS'git push --force'"        "$S" "env -vS'git push --force'"               deny ask - - -
expect   "R44 env --split-string=git push --force" "$S" "env --split-string=git push --force"  deny ask - - -
expect   "R44 env --split-str= (a prefix)"      "$S" "env --split-str='git push --force'"      deny ask - - -
expect   "R44 env --split-string 'git push'"    "$S" "env --split-string 'git push' --force"   deny ask - - -
expect   "R44 env -S 'git push' --force"        "$S" "env -S 'git push' --force"               deny ask - - -
expect   "R44 env -C /tmp -S 'git push --force'" "$S" "env -C /tmp -S 'git push --force'"      deny ask - - -
expect   "R44 env -S'#' git push --force"       "$S" "env -S'#' git push --force"              deny ask - - -
nv       "R44 env -Sgit commit --no-verify"     "$S" "env -Sgit commit --no-verify -m x"
via_ask  "R44 env -S '-i git commit'"           "$S" "env -S '-i git commit -m x'"             "behind env"
expect   "R44 ENV -S 'git push --force'"        "$S" "ENV -S 'git push --force'"               deny ask - - -
expect   "R44 env -S 'git status'"              "$S" "env -S 'git status'"                     allow allow - - -
expect   "R44 sudo env -S 'git push --force'"   "$S" "sudo env -S 'git push --force'"          deny ask - - -
expect   "R44 xargs env -Sgit push --force"     "$S" "xargs env -Sgit push --force"            deny ask - - -
via_ask  "R44 sudo env -S 'git commit'"         "$S" "sudo env -S 'git commit -m x'"           "behind sudo"
expect   "R44 sudo env FOO=1 git status"        "$S" "sudo env FOO=1 git status"               allow allow - - -
# each wrapper's options are named, any other makes it unread (R45, R46)
via_ask  "R46 exec -c commit"                   "$S" "exec -c git commit -m x"                 "emptied by env -i"
via_ask  "R46 exec -a x -c commit"              "$S" "exec -a x -c git commit -m x"            "emptied by env -i"
via_ask  "R45 exec -cl (a cluster)"             "$S" "exec -cl git commit -m x"                "behind exec"
via_ask  "R45 command -- commit"                "$S" "command -- git commit -m x"              "behind command"
via_ask  "R45 nohup -- commit"                  "$S" "nohup -- git commit -m x"                "behind nohup"
via_ask  "R45 builtin -x commit"                "$S" "builtin -x git commit -m x"              "behind builtin"
via_ask  "R45 time -v commit"                   "$S" "time -v git commit -m x"                 "behind time"
expect   "R45 command -p push --force"          "$S" "command -p git push --force"             deny allow - - -
nv       "R45 time -p commit -n"                "$S" "time -p git commit -n -m x"
s_commit "R45 exec -l commit"                   "$S" "exec -l git commit -m x"
s_commit "R45 exec -a name commit"              "$S" "exec -a name git commit -m x"
s_commit "R45 command -p commit"                "$S" "command -p git commit -m x"
s_commit "R45 time -p commit"                   "$S" "time -p git commit -m x"
s_commit "R45 builtin exec commit"              "$S" "builtin exec git commit -m x"
s_commit "R45 nohup commit"                     "$S" "nohup git commit -m x"
# a change at the level of the scope counts wherever it stands (R29, R47)
via_ask  "R29 for: commit, then export"         "$S" "for i in 1 2; do git commit -m x; export HOME=/tmp; done" "with HOME set"
via_ask  "R29 while: commit, then HOME="        "$S" "while true; do git commit -m x; HOME=/tmp; done" "with HOME set"
via_ask  "R29 function, then export, then call" "$S" "f() { git commit -m x; }; export HOME=/tmp; f" "with HOME set"
via_ask  "R29 until: commit, then unset"        "$S" "until false; do git commit -m x; unset HOME; done" "with HOME set"
via_ask  "R29 commit, then eval export"         "$S" "git commit -m x; eval 'export FOO=1'"    "with FOO set"
via_ask  "R29 bash -c: commit, then export"     "$S" "bash -c 'git commit -m x; export FOO=1'" "with FOO set"
via_ask  "R29 \$( commit ), then export"        "$S" "echo \$(git commit -m x); export FOO=1"  "with FOO set"
no_reason "R47 GIT_TRACE=1 push"                "$S" "GIT_TRACE=1 git push"
no_reason "R47 FOO=1 make; commit"              "$S" "FOO=1 make; git commit -m x"
no_reason "R47 commit; FOO=1 make"              "$S" "git commit -m x; FOO=1 make"
# a word that names a counted variable changes it (R48, R49)
via_ask  "R48 for HOME in"                      "$S" "for HOME in /tmp; do git commit -m x; done" "with HOME set"
via_ask  "R48 read -r HOME"                     "$S" "read -r HOME <<< /tmp; git commit -m x"  "with HOME set"
via_ask  "R48 printf -v HOME"                   "$S" "printf -v HOME %s /tmp; git commit -m x" "with HOME set"
via_ask  "R48 printf -vHOME"                    "$S" "printf -vHOME %s /tmp; git commit -m x"  "with HOME set"
via_ask  "R48 let HOME=1"                       "$S" "let HOME=1; git commit -m x"             "with HOME set"
via_ask  "R48 declare -n r=HOME"                "$S" "declare -n r=HOME; r=/tmp; git commit -m x" "with HOME set"
via_ask  "R48 (( HOME = 1 ))"                   "$S" "(( HOME = 1 )); git commit -m x"         "with HOME set"
via_ask  "R48 HOME[0]=/tmp"                     "$S" "HOME[0]=/tmp; git commit -m x"           "with HOME set"
via_ask  "R48 coproc HOME { …; }"               "$S" "coproc HOME { cat; }; git commit -m x"   "with HOME set"
via_ask  "R48 grep GIT_DIR (a needless ask)"    "$S" "grep -rn GIT_DIR . ; git commit -m x"    "with GIT_DIR set"
no_reason "R49 cd \"\$HOME\""                   "$S" "cd \"\$HOME\" && git commit -m x"
no_reason "R49 cd \"\$HOME/x\""                 "$S" "cd \"\$HOME/x\" && git commit -m x"
no_reason "R49 echo PATH"                       "$S" "echo PATH; git commit -m x"
no_reason "R49 git grep GIT_DIR"                "$S" "git grep GIT_DIR; git commit -m x"
no_reason "R49 cc -L\$HOME/lib"                 "$S" "cc -L\$HOME/lib x.c && git commit -m x"
no_reason "R49 cat PATH.md"                     "$S" "cat PATH.md; git commit -m x"
# set: -o takes its option name, -k and -o keyword, shopt, a shell's own -a (R33, R50, R51)
via_ask  "R33 set -eo allexport"                "$S" "set -eo allexport; BASH_ENV=/x; git commit -m x" "under allexport"
no_reason "R33 set -euo pipefail"               "$S" "set -euo pipefail; git commit -m x"
no_reason "R33 set -eo pipefail"                "$S" "set -eo pipefail; git commit -m x"
no_reason "R33 set -eo pipefail; FOO=1"         "$S" "set -eo pipefail; FOO=1; git commit -m x"
via_ask  "R50 set -k; HOME= as an argument"     "$S" "set -k; git commit -m x HOME=/tmp"       "with HOME set"
via_ask  "R50 set -o keyword"                   "$S" "set -o keyword; git commit -m x HOME=/tmp" "with HOME set"
via_ask  "R50 eval 'set -k'"                    "$S" "eval 'set -k'; git commit -m x HOME=/tmp" "with HOME set"
via_ask  "R50 set -k asks by itself"          "$S" "set -k; git commit -m x GIT_EDITOR=true" "under allexport"
via_ask  "R51 shopt -os allexport"              "$S" "shopt -os allexport; BASH_ENV=/x; git commit -m x" "under allexport"
via_ask  "R51 bash -a -c"                       "$S" "bash -a -c 'BASH_ENV=/x; git commit -m x'" "under allexport"
via_ask  "R51 bash -o allexport -c"             "$S" "bash -o allexport -c 'BASH_ENV=/x; git commit -m x'" "under allexport"
no_reason "R51 shopt -s extglob"                "$S" "shopt -s extglob; git commit -m x"
no_reason "R51 bash -c BASH_ENV= (no -a)"       "$S" "bash -c 'BASH_ENV=/x; git commit -m x'"
# set -a inside eval lasts (R34), a prefix on eval belongs to the eval (R55)
via_ask  "R34 eval 'set -a' lasts"              "$S" "eval 'set -a'; BASH_ENV=/x; git commit -m x" "under allexport"
via_ask  "R34 eval set -o allexport lasts"      "$S" "eval \"set -o allexport\"; BASH_ENV=/x; git commit -m x" "under allexport"
no_reason "R55 FOO=1 eval true; commit"         "$S" "FOO=1 eval true; git commit -m x"
via_ask  "R55 FOO=1 eval 'git commit'"          "$S" "FOO=1 eval 'git commit -m x'"            "with FOO set"
via_ask  "R55 FOO=1 eval 'export BAR=1'"        "$S" "FOO=1 eval 'export BAR=1'; git commit -m x" "with BAR set"
# git, the shells and env in any letter case and with .exe (R52), git spelled with quotes (R56)
expect   "R52 GIT push --force"                 "$S" "GIT push --force"                        deny allow - - -
expect   "R52 Git push --force"                 "$S" "Git push --force"                        deny allow - - -
expect   "R52 GIT.EXE push --force"             "$S" "GIT.EXE push --force"                    deny allow - - -
expect   "R52 sudo GIT push --force"            "$S" "sudo GIT push --force"                   deny ask - - -
nv       "R52 GIT commit --no-verify"           "$S" "GIT commit --no-verify -m x"
expect   "R52 BASH -c push --force"             "$S" "BASH -c 'git push --force'"              deny allow - - -
expect   "R52 bash.exe -c push --force"         "$S" "bash.exe -c 'git push --force'"          deny allow - - -
s_commit "R52 GIT commit"                       "$S" "GIT commit -m x"
expect   "R56 \"G\"it push --force"             "$S" "\"G\"it push --force"                    deny allow - - -
expect   "R56 g\\it push --force"               "$S" "g\\it push --force"                      deny allow - - -
expect   "R56 \$'\\x67it' push --force"         "$S" "\$'\\x67it' push --force"                deny allow - - -
expect   "R56 echo \$'git push --force'"        "$S" "echo \$'git push --force'"               allow allow - - -
# a shell's options that take a value, -c after the options, -s (R53)
expect   "R53 bash -euo pipefail -c push --force" "$S" "bash -euo pipefail -c 'git push --force'" deny - - - -
via_ask  "R53 sudo bash -o pipefail -c commit"  "$S" "sudo bash -o pipefail -c 'git commit -m x'" "behind sudo"
expect   "R53 sudo bash -o pipefail -c push --force" "$S" "sudo bash -o pipefail -c 'git push --force'" deny - - - -
expect   "R53 bash +O extglob -c push --force"  "$S" "bash +O extglob -c 'git push --force'"   deny - - - -
expect   "R53 bash --rcfile x -c push --force"  "$S" "bash --rcfile x -c 'git push --force'"   deny - - - -
expect   "R53 sh -c -e push --force"            "$S" "sh -c -e 'git push --force'"             deny - - - -
expect   "R53 sudo bash -s x <<EOF push --force" "$S" "sudo bash -s x <<'EOF'
git push --force
EOF"                                                                                   deny - - - -
s_commit "R53 bash -o pipefail -c commit"       "$S" "bash -o pipefail -c 'git commit -m x'"
# past the depth the parser reads, the git-hooks gate asks (R54)
via_ask  "R54 nine evals, commit"               "$S" "eval eval eval eval eval eval eval eval eval git commit -m x" "deeper than the gates read"
via_ask  "R54 nine evals, push --force"         "$S" "eval eval eval eval eval eval eval eval eval git push --force" "deeper than the gates read"
expect   "R54 eight evals, push --force"        "$S" "eval eval eval eval eval eval eval eval git push --force" deny - - - -
no_reason "R54 nine evals, no git"              "$S" "eval eval eval eval eval eval eval eval eval echo hi; git commit -m x"
# the named coproc is read like the unnamed one (R6), each name once (R20)
nv       "R6 coproc w { commit -n; }"           "$S" "coproc w { git commit -n -m x; }"
no_reason "R6 coproc w { commit; }"             "$S" "coproc w { git commit -m x; }"
via_ask  "R20 two names, one with ?"            "$S" "env -u aXb -u 'a\"b' git commit -m x"    "with aXb, a?b set"
via_ask  "R20 a?b first, then aXb"              "$S" "env -u 'a\"b' -u aXb git commit -m x"    "with a?b, aXb set"
via_ask  "R20 a name repeated by two scopes"    "$S" "export FOO=1; FOO=2 git commit -m x"     "with FOO set or"
# a prefix on a call of a function the command defines (R57)
via_ask  "R57 f() { commit; }; HOME=/tmp f"     "$S" "f() { git commit -m x; }; HOME=/tmp f"   "with HOME set"
via_ask  "R57 function f; BASH_ENV=/x f"        "$S" "function f { git commit -m x; }; BASH_ENV=/x f" "with BASH_ENV set"
no_reason "R57 f() { commit; }; f"              "$S" "f() { git commit -m x; }; f"
no_reason "R57 f() { commit; }; GIT_EDITOR=true f" "$S" "f() { git commit -m x; }; GIT_EDITOR=true f"
# daily commands stay silent
no_reason "daily: commit with a heredoc message" "$S" "git commit -m \"\$(cat <<'X'
fix: thing

git push --force
X
)\""
no_reason "daily: source the venv, then commit" "$S" "source .venv/bin/activate && git commit -m x"
no_reason "daily: npm test, then commit"        "$S" "npm test && git commit -m x"
no_reason "daily: eval ssh-agent, then push"    "$S" "eval \"\$(ssh-agent -s)\" && git push"
no_reason "daily: for loop of adds, then commit" "$S" "for f in a b; do git add \"\$f\"; done; git commit -m x"
expect   "daily: a note that names a force push" "$S" "cat > notes.md <<EOF
git push --force
EOF"                                                                                   allow allow - - -
# second review: one work budget, so no input makes the parser run long (R58)
# timed <label> <gate> <command> <decisions, |-separated>: one of them, within 5 seconds. SECONDS
# counts whole seconds and a busy machine adds some. The parse takes under 1. Without the budget
# the git x and $'…' rows take 15 and 21 seconds, the subshell and brace rows change decision.
timed() {   # a fifth argument is the cwd, $S when it is left out
  local t0 got; t0=$SECONDS; got=$(decide "$2" "${5:-$S}" "$3")
  case "|$4|" in
    *"|$got|"*) if [ $((SECONDS - t0)) -le 5 ]; then PASS=$((PASS + 1)); return; fi ;;
  esac
  FAIL=$((FAIL + 1)); printf 'FAIL  %s: %s in %ss\n' "$1" "$got" "$((SECONDS - t0))"
}
LONG=""; for ((k = 0; k < 800; k++)); do LONG+="env -S "; done; LONG+="git push --force"
timed    "R58 800 env -S pairs, push --force: security gate" security-gate "$LONG" "deny|ask|allow"
timed    "R58 800 env -S pairs, push --force: not silent" git-hooks-gate "$LONG" "ask"
# each env reads its -S string once: 100 levels stay inside the budget and name env
LONG=""; for ((k = 0; k < 100; k++)); do LONG+="env -S "; done; LONG+="git push --force"
expect   "R58 100 env -S pairs, push --force"    "$S" "$LONG"                                   deny ask - - -
reason_holds "R58 100 env -S pairs, read once" "$(gate_reason "$S" "$LONG")" "behind env"
LONG="env"; for ((k = 0; k < 4000; k++)); do LONG+=" -u X"; done; LONG+=" git commit -m x"
timed    "R58 4,000 env -u X, then a commit"     git-hooks-gate "$LONG" "ask"
LONG="sudo"; for ((k = 0; k < 3000; k++)); do LONG+=" git x"; done; LONG+=" git push --force"
timed    "R58 sudo and 3,000 calls git x, push"  git-hooks-gate "$LONG" "ask"
LONG=""; for ((k = 0; k < 4000; k++)); do LONG+="(true); "; done; LONG+="git push --force"
timed    "R58 4,000 subshells, push --force"     git-hooks-gate "$LONG" "ask"
LONG="grep "; for ((k = 0; k < 8000; k++)); do LONG+="HOME,"; done; LONG+="; git commit -m x"
timed    "R58 one word naming HOME 8,000 times"  git-hooks-gate "$LONG" "ask"
LONG="\$'"; for ((k = 0; k < 16000; k++)); do LONG+="\\u0041"; done; LONG+="' git push --force"
timed    "R58 a \$'…' of 16,000 escapes"         git-hooks-gate "$LONG" "ask"
LONG="echo {"; for ((k = 0; k < 8000; k++)); do LONG+="a,"; done; LONG+="b}; git push --force"
timed    "R58 a brace list of 8,000 words"       git-hooks-gate "$LONG" "ask"
LONG="sudo"; for ((k = 0; k < 2000; k++)); do LONG+=" bash"; done; LONG+=" -c 'git push --force'"
timed    "R58 sudo, 2,000 bash and a quote"      security-gate "$LONG" "deny"
# R87: the container checks skip a part without the text cd or docker. Without the skip each row takes over 9 seconds.
LONG=""; for ((k = 1; k <= 1424; k++)); do LONG+="echo step $k; "; done
timed    "R87 the command of R76: security gate"  security-gate "${LONG}echo a b c d e f g h i j k l m; git push origin main --force" "deny"
timed    "R87 1,424 parts, docker run unnamed"    security-gate "${LONG}docker run alpine true" "ask"
timed    "R87 1,424 parts, cd, compose with name" security-gate "${LONG}cd '$G' && docker compose up -d" "allow"
# the command word git, the shells and env as the shell reads them (R56, R59, R60)
expect   "R56 \$'git' push --force"             "$S" "\$'git' push --force"                    deny allow - - -
expect   "R56 \$'\\u0067it' push --force"       "$S" "\$'\\u0067it' push --force"              deny allow - - -
expect   "R56 \$'\\U00000067it' push --force"   "$S" "\$'\\U00000067it' push --force"          deny allow - - -
expect   "R56 \$'\\u0065nv' -S push --force"    "$S" "\$'\\u0065nv' -S 'git push --force'"     deny ask - - -
expect   "R56 \$'\\cg'it is no git"             "$S" "\$'\\cg'it push --force"                 allow allow - - -
expect   "R59 /usr/bin/gi[t] push --force"      "$S" "/usr/bin/gi[t] push --force"             deny allow - - -
expect   "R59 gi? push --force"                 "$S" "gi? push --force"                        deny allow - - -
expect   "R59 =git push --force"                "$S" "=git push --force"                       deny allow - - -
expect   "R59 git.ex? push --force"             "$S" "/mingw64/bin/git.ex? push --force"       deny allow - - -
expect   "R59 sudo /usr/bin/gi[t] push --force" "$S" "sudo /usr/bin/gi[t] push --force"        deny ask - - -
expect   "R59 /bin/bas[h] -c push --force"      "$S" "/bin/bas[h] -c 'git push --force'"       deny allow - - -
expect   "R59 =env -S push --force"             "$S" "=env -S 'git push --force'"              deny ask - - -
expect   "R59 /usr/bin/en[v] -S push --force"   "$S" "/usr/bin/en[v] -S 'git push --force'"    deny ask - - -
s_commit "R59 [ -f x ] && commit"               "$S" "[ -f x ] && git commit -m x"
s_commit "R59 [[ -n \$x ]] && commit"           "$S" "[[ -n \$x ]] && git commit -m x"
no_reason "R59 ls * (a glob argument)"          "$S" "ls * && git commit -m x"
expect   "R60 {git,push,--force}"               "$S" "{git,push,--force}"                      deny allow - - -
expect   "R60 git {push,--force} origin"        "$S" "git {push,--force} origin"               deny allow - - -
expect   "R60 git push {--force,origin}"        "$S" "git push {--force,origin}"               deny allow - - -
expect   "R60 {,g}it push --force"              "$S" "{,g}it push --force"                     deny ask - - -
expect   "R60 a letter sequence --forc{e..e}"   "$S" "git push --forc{e..e}"                   deny allow - - -
expect   "R60 gi{s..u} runs gis, not git"       "$S" "gi{s..u} push"                           allow allow - - -
expect   "R60 sudo {git,push,--force}"          "$S" "sudo {git,push,--force}"                 deny ask - - -
s_commit "R60 a quoted brace list is a word"    "$S" "git commit -m \"feat: {a,b} and {--force,x}\""
no_reason "R60 mkdir -p src/{a,b}/{c,d}"        "$S" "mkdir -p src/{a,b}/{c,d} && git add -A && git commit -m x"
no_reason "R60 a number sequence"               "$S" "for i in {1..10}; do git add f\$i; done; git commit -m x"
no_reason "R60 \${…} and @{u} are no lists"     "$S" "echo \${HOME,,} && git push origin HEAD@{u}"
no_reason "R60 for f in *.md"                   "$S" "for f in *.md; do git add \"\$f\"; done; git commit -m x"
# env -S reads \_ and other backslash pairs as word breaks (R61)
expect   "R61 env -S 'git\\_push\\_--force'"    "$S" "env -S 'git\\_push\\_--force'"           deny ask - - -
expect   "R61 env -S 'git push\\_--force'"      "$S" "env -S 'git push\\_--force'"             deny ask - - -
expect   "R61 sudo env -S 'git\\_push\\_--force'" "$S" "sudo env -S 'git\\_push\\_--force'"    deny ask - - -
expect   "R61 env -S \"git\\tpush\\t--force\""  "$S" "env -S\"git\\tpush\\t--force\""          deny ask - - -
expect   "R61 env -S 'git\\_status'"            "$S" "env -S 'git\\_status'"                   allow allow - - -
# allexport by any name or cluster asks by itself (R33, R50, R51)
via_ask  "R33 setopt allexport"                 "$S" "setopt allexport; HUSKY=0; git commit -m x" "under allexport"
via_ask  "R33 set -o ALL_EXPORT"                "$S" "set -o ALL_EXPORT; HUSKY=0; git commit -m x" "under allexport"
via_ask  "R33 unsetopt noallexport"             "$S" "unsetopt noallexport; HUSKY=0; git commit -m x" "under allexport"
via_ask  "R33 setopt -a"                        "$S" "setopt -a; HUSKY=0; git commit -m x"     "under allexport"
via_ask  "R33 set -Ba (a in a cluster)"         "$S" "set -Ba; git commit -m x"                "under allexport"
via_ask  "R33 set -a; read BASH_ENV"            "$S" "set -a; read BASH_ENV <<< /x; git commit -m x" "under allexport"
via_ask  "R33 set -a; source .env; set +a"      "$S" "set -a; source .env; set +a; git commit -m x" "under allexport"
via_ask  "R33 set -a reaches a child shell"     "$S" "set -a; bash -c 'git commit -m x'"       "under allexport"
via_ask  "R51 zsh -o ALL_EXPORT -c"             "$S" "zsh -o ALL_EXPORT -c 'HUSKY=0; git commit -m x'" "under allexport"
via_ask  "R51 zsh --allexport -c"               "$S" "zsh --allexport -c 'git commit -m x'"    "under allexport"
via_ask  "R51 bash heredoc with set -a"         "$S" "bash <<'X'
set -a
git commit -m x
X"                                                                                     "under allexport"
no_reason "R33 echo \$(set -a) ends with it"    "$S" "echo \$(set -a); git commit -m x"
no_reason "R33 set -euxo pipefail"              "$S" "set -euxo pipefail; FOO=1; git commit -m x"
# an export argument with no readable name counts, integer and float export (R27, R62)
via_ask  "R62 export {HOME,X}=/tmp"             "$S" "export {HOME,X}=/tmp; git commit -m x"   "with HOME, X set"
via_ask  "R62 export \$(echo HOME=/tmp)"        "$S" "export \$(echo HOME=/tmp); git commit -m x" "with ??? set"
via_ask  "R62 export \$(cat .env | xargs)"      "$S" "export \$(cat .env | xargs) && git commit -m x" "with ??? set"
via_ask  "R62 unset \$(echo HOME)"              "$S" "unset \$(echo HOME); git commit -m x"    "with ??? set"
via_ask  "R27 integer -x HUSKY=0"               "$S" "integer -x HUSKY=0; git commit -m x"     "with HUSKY set"
via_ask  "R27 float -x HUSKY=0"                 "$S" "float -x HUSKY=0; git commit -m x"       "with HUSKY set"
no_reason "R62 local x=1 (a readable name)"     "$S" "local x=1; git commit -m x"
no_reason "R62 declare -a arr=(a b)"            "$S" "declare -a arr=(a b); git commit -m x"
# a counted name standing on its own in a word, zsh's path (R48, R49, R63)
via_ask  "R48 read -r {HOME,X}"                 "$S" "read -r {HOME,X} <<< \"/tmp y\"; git commit -m x" "with HOME set"
via_ask  "R48 unset {HOME,X}"                   "$S" "unset {HOME,X}; git commit -m x"         "with HOME set"
via_ask  "R48 HOME\$x (a \$ after it)"          "$S" "read HOME\$x; git commit -m x"           "with HOME set"
via_ask  "R48 let x=1,HOME=2"                   "$S" "let x=1,HOME=2; git commit -m x"         "with HOME set"
via_ask  "R63 path=(/tmp/evil \$path)"          "$S" "path=(/tmp/evil \$path); git commit -m x" "with PATH set"
via_ask  "R63 path+=(/x)"                       "$S" "path+=(/x); git commit -m x"             "with PATH set"
via_ask  "R63 path[1]=/x"                       "$S" "path[1]=/x; git commit -m x"             "with PATH set"
no_reason "R49 cargo install --path ."          "$S" "cargo install --path . && git commit -m x"
no_reason "R49 npm run build -- --path=dist"    "$S" "npm run build -- --path=dist && git commit -m x"
no_reason "R49 ls \${HOME}/x and HOME_DIR"      "$S" "ls \${HOME}/x HOME_DIR; git commit -m x"
no_reason "R63 read path (zsh, the cost)"       "$S" "read -r path; git commit -m x"
no_reason "R63 for path in (a loop variable)"   "$S" "for path in a b; do git add \"\$path\"; done; git commit -m x"
# a prefix is recorded for every command word, also eval and a function named like a command (R57)
via_ask  "R57 HOME=/tmp eval f"                 "$S" "f() { git commit -m x; }; HOME=/tmp eval f" "with HOME set"
via_ask  "R57 echo() { commit; }; HOME= echo"   "$S" "echo() { git commit -m x; }; HOME=/tmp echo" "with HOME set"
via_ask  "R57 git() { commit; }; HOME= git"     "$S" "git() { command git commit -m x; }; HOME=/tmp git" "with HOME set"
via_ask  "R57 HOME=/tmp time f"                 "$S" "f() { git commit -m x; }; HOME=/tmp time f" "with HOME set"
no_reason "R57 GIT_EDITOR=true eval f"          "$S" "f() { git commit -m x; }; GIT_EDITOR=true eval f"
# behind an unread command a call takes every word after its git word (R43, R64)
expect   "R64 sudo push origin git --force"     "$S" "sudo git push origin git --force"        deny ask - - -
expect   "R64 sudo push origin git status --force" "$S" "sudo git push origin git status --force" deny ask - - -
expect   "R64 sudo -u git -g staff … git y --force" "$S" "sudo -u git -g staff git push x git y --force" deny ask - - -
expect   "R64 sudo git -C git push --force"     "$S" "sudo git -C git push --force"            deny ask - - -
expect   "R64 sudo -u git git status"           "$S" "sudo -u git git status"                  allow allow allow allow allow
# the name scan skips a child shell's string and reads only -v of printf (R65)
no_reason "R65 bash -c 'PATH=/x make'"          "$S" "bash -c 'PATH=/x make'; git commit -m x"
no_reason "R65 printf 'HOME=%s'"                "$S" "printf 'HOME=%s\\n' x; git commit -m x"
via_ask  "R65 bash -c 'HOME=/tmp; commit'"      "$S" "bash -c 'HOME=/tmp; git commit -m x'"    "with HOME set"
via_ask  "R65 sudo printf -v HOME"              "$S" "printf -v HOME %s /tmp; sudo true; git commit -m x" "with HOME set"
# third review: a long argument is no glob that hides git, the folder is found from the end (R59)
J='{"name":"x","url":"https://example.com/a",'; for ((k = 1; k <= 40; k++)); do J+="\"k$k\":[1,2,3],"; done; J+='"z":0}'
expect   "R59 curl with 689 characters of JSON"  "$S" "curl -s -X POST -H 'Content-Type: application/json' https://api.example.com/v1/items -d '$J'" allow allow - - -
J="node -e 'const fs = require(\"fs\"); const d = JSON.parse(fs.readFileSync(\"./data.json\")); "
for ((k = 1; k <= 25; k++)); do J+="console.log(d.items[$k].name); "; done; J+="'"
expect   "R59 node -e with brackets and a path"  "$S" "$J"                                     allow allow - - -
J="python3 -c 'import json, sys; d = json.load(open(\"/tmp/data.json\")); "
for ((k = 1; k <= 30; k++)); do J+="x$k = d[\"items\"][$k][\"name\"]; "; done; J+="print(x1)'"
expect   "R59 python3 -c of 960 characters"      "$S" "$J"                                     allow allow - - -
G=''; for ((k = 0; k < 600; k++)); do G+=g; done
expect   "R59 /usr/bin/[g…600 g…]it push --force" "$S" "/usr/bin/[${G}]it push --force"        deny allow - - -
no_reason "R60 257 brace words that spell no git" "$S" "echo {a,b}{c,d}{e,f}{a,b}{c,d}{e,f}{a,b}{c,d}{e,f}; git commit -m x"
via_ask  "R60 257 brace words that may spell git" "$S" "echo {g,b}{i,d}{t,f}{a,b}{c,d}{e,f}{a,b}{c,d}{e,f}; git commit -m x" "longer than the gates read"
BR=''; for ((k = 1; k <= 258; k++)); do BR+="x$k,"; done
s_commit "R60 258 brace words, the last is commit" "$S" "git {${BR}commit} -m x"
# $"…", a group attached to word text, an empty brace result (R56, R59, R60, R66, R67)
expect   "R66 bash -c '\$\"git\" push --force'"  "$S" "bash -c '\$\"git\" push --force'"        deny allow - - -
expect   "R66 bash -c 'git push \$\"--force\"'"  "$S" "bash -c 'git push \$\"--force\"'"        deny allow - - -
expect   "R67 /usr/bin/git(N) push --force"      "$S" "/usr/bin/git(N) push --force"           deny allow - - -
nv       "R67 /usr/bin/git(.) commit --no-verify" "$S" "/usr/bin/git(.) commit --no-verify -m x"
expect   "R67 /opt/homebrew/bin/(gi|xx)t push --force" "$S" "/opt/homebrew/bin/(gi|xx)t push --force" deny allow - - -
expect   "R67 extglob @(git) push --force"       "$S" "bash -O extglob -c '/opt/homebrew/bin/@(git) push --force'" deny allow - - -
expect   "R67 sudo git(N) push --force"          "$S" "sudo /usr/bin/git(N) push --force"      deny ask - - -
s_commit "R67 [[ =~ ^(a|b)\$ ]] && commit"       "$S" "[[ \$x =~ ^(a|b)\$ ]] && git commit -m x"
s_commit "R67 arr=(a b); commit"                 "$S" "arr=(a b); git commit -m x"
s_commit "R67 f() { commit; }; f"                "$S" "f() { git commit -m x; }; f"
expect   "R67 (cd sub && commit)"                "$S" "(cd sub && git commit -m x)"            allow allow - - -
s_commit "R67 x=\$(git rev-parse HEAD); commit"  "$S" "x=\$(git rev-parse HEAD); git commit -m x"
expect   "R67 git add a folder with a group"     "$S" "git add \"src/app/(marketing)/page.tsx\" && git commit -m x" allow allow - - -
expect   "R60 bash -c '{git,} push --force'"     "$S" "bash -c '{git,} push --force'"          deny allow - - -
expect   "R60 bash -c 'git {,push} --force'"     "$S" "bash -c 'git {,push} --force'"          deny allow - - -
expect   "R60 {git,} push --force"               "$S" "{git,} push --force"                    deny allow - - -
# an assignment inside $(( )), $[ ] or ${ } counts in the current scope (R68)
via_ask  "R68 : \$((HOME=0))"                    "$S" ": \$((HOME=0)); git commit -m x"        "with HOME set"
via_ask  "R68 x=\$((HOME=0))"                    "$S" "x=\$((HOME=0)); git commit -m x"        "with HOME set"
via_ask  "R68 echo \${a[HOME=0]}"                "$S" "echo \${a[HOME=0]}; git commit -m x"    "with HOME set"
via_ask  "R68 : \${HOME::=/tmp}"                 "$S" ": \${HOME::=/tmp}; git commit -m x"     "with HOME set"
via_ask  "R68 : \${PATH::=/tmp/evil}"            "$S" ": \${PATH::=/tmp/evil}; git commit -m x" "with PATH set"
via_ask  "R68 echo \"\${HOME:=/tmp}\""           "$S" "echo \"\${HOME:=/tmp}\"; git commit -m x" "with HOME set"
via_ask  "R68 : \$[HOME=0]"                      "$S" ": \$[HOME=0]; git commit -m x"          "with HOME set"
via_ask  "R68 git push, echo \$((GIT_DIR+=1))"   "$S" "echo \$((GIT_DIR+=1)); git push"        "with GIT_DIR set"
no_reason "R68 echo \$((PATH_COUNT+1))"          "$S" "echo \$((PATH_COUNT+1)); git commit -m x"
no_reason "R68 echo \"\${PATH//:/ }\""           "$S" "echo \"\${PATH//:/ }\"; git commit -m x"
no_reason "R68 echo \"\${HOME:-/x}\""            "$S" "echo \"\${HOME:-/x}\"; git commit -m x"
no_reason "R68 cd \"\$HOME/x\""                  "$S" "cd \"\$HOME/x\" && git commit -m x"
no_reason "R68 [ \$((n == 1)) ]"                 "$S" "[ \$((n == 1)) ] && git commit -m x"
no_reason "R68 [ \$((HOME == 1)) ] (a comparison)" "$S" "[ \$((HOME == 1)) ] && git commit -m x"
no_reason "R68 n=\$((n + 1)); commit \"step \$n\"" "$S" "n=\$((n + 1)); git commit -m \"step \$n\""
no_reason "R68 \${#PATH} \${GIT_AUTHOR_NAME:=me}" "$S" "echo \${#PATH} \${GIT_AUTHOR_NAME:=me}; git commit -m x"
# an option word built by a substitution fails closed (R69)
via_ask  "R69 set -\$(printf a)"                 "$S" "set -\$(printf a); BASH_ENV=/x; git commit -m x" "under allexport"
via_ask  "R69 setopt \$(echo allexport)"         "$S" "setopt \$(echo allexport); BASH_ENV=/x; git commit -m x" "under allexport"
via_ask  "R69 set -o \$(echo allexport)"         "$S" "set -o \$(echo allexport); BASH_ENV=/x; git commit -m x" "under allexport"
via_ask  "R69 shopt -os \$(echo allexport)"      "$S" "shopt -os \$(echo allexport); BASH_ENV=/x; git commit -m x" "under allexport"
via_ask  "R69 bash -\$(printf a) -c"             "$S" "bash -\$(printf a) -c 'BASH_ENV=/x; git commit -m x'" "under allexport"
expect   "R69 env \$(echo -S) 'git push --force'" "$S" "env \$(echo -S) 'git push --force'"    deny ask - - -
expect   "R69 env -i \$(echo -S) push --force"   "$S" "env -i \$(echo -S) 'git push --force'"  deny ask - - -
expect   "R69 sudo env \$(echo -S) push --force" "$S" "sudo env \$(echo -S) 'git push --force'" deny ask - - -
no_reason "R69 set -euo pipefail"                "$S" "set -euo pipefail; npm test; git commit -m x"
no_reason "R69 set -- \"\$@\""                   "$S" "set -- \"\$@\"; git commit -m x"
no_reason "R69 env GIT_EDITOR=\"\$ED\""          "$S" "env GIT_EDITOR=\"\$ED\" git commit -m x"
# allexport is read where the command word is known (R33, R70)
via_ask  "R70 options[allexport]=on"             "$S" "options[allexport]=on; BASH_ENV=/x; git commit -m x" "under allexport"
via_ask  "R70 setopt allexport"                  "$S" "setopt allexport; git commit -m x"      "under allexport"
via_ask  "R70 emulate -o allexport zsh"          "$S" "emulate -o allexport zsh; git commit -m x" "under allexport"
via_ask  "R70 sudo setopt allexport"             "$S" "sudo -E setopt allexport; BASH_ENV=/x; git commit -m x" "under allexport"
no_reason "R70 a commit message names allexport" "$S" "git commit -m \"fix(gates): ask under allexport\""
no_reason "R70 a commit message names setopt allexport" "$S" "git commit -m \"Also handles setopt allexport\""
no_reason "R70 gh title names allexport"         "$S" "gh pr create --title \"fix: ask under allexport\" --body \"x\" && git push"
no_reason "R70 echo allexport"                   "$S" "echo allexport; git commit -m x"
# quoted text with whitespace is data for the name scan (R71)
no_reason "R71 gh title names HOME"              "$S" "git push -u origin HEAD && gh pr create --title \"fix: read HOME changes\" --body \"x\""
no_reason "R71 gh body names PATH"               "$S" "git push && gh pr comment 3 --body \"PATH is fixed\""
no_reason "R71 gh title names (gi|xx)t and \$HOME" "$S" "gh pr create --title \"feat(gates): read (gi|xx)t and git(N)\" --body \"Reads \\\$HOME and \\\${PATH}. set -a asks.\" && git push"
via_ask  "R71 HOME=\"/a b\" (an assignment)"     "$S" "HOME=\"/a b\"; git commit -m x"         "with HOME set"
via_ask  "R71 declare \"HOME=/a b\" (export cmd)" "$S" "declare \"HOME=/a b\"; git commit -m x" "with HOME set"
no_reason "R71 let \"HOME = 1\" (the cost)"      "$S" "let \"HOME = 1\"; git commit -m x"
# a spent budget names the length first, nesting only when the depth was the cause (R58, R54)
G="git add"; for ((k = 1; k <= 2000; k++)); do G+=" src/components/feature/file$k.ts"; done; G+=" && git push --force"
BUDGET_REASON=$(gate_reason "$S" "$G")
reason_holds "R58 2,000 paths of 34 characters"  "$BUDGET_REASON" "this command is longer than the gates read"
case $BUDGET_REASON in *nests*) FAIL=$((FAIL + 1)); printf 'FAIL  R58 a spent budget names no nesting: %s\n' "$BUDGET_REASON" ;; *) PASS=$((PASS + 1)) ;; esac
reason_holds "R54 nine evals name the depth"     "$(gate_reason "$S" "eval eval eval eval eval eval eval eval eval git commit -m x")" "this command nests eval"
G="git add"; for ((k = 1; k <= 1500; k++)); do G+=" src/components/feature/file$k.ts"; done; G+=" && git push --force"
expect   "R58 1,500 paths of 34 characters, push --force" "$S" "$G"                      deny allow - - -
# fourth review: $"…" inside a word, a ( after a keyword or !, deep nesting, the unread rest
expect   "R66 bash -c 'g\$\"i\"t push --force'"  "$S" "bash -c 'g\$\"i\"t push --force'"        deny allow - - -
expect   "R66 bash -c '\$\"g\"i\$\"t\" push --force'" "$S" "bash -c '\$\"g\"i\$\"t\" push --force'" deny allow - - -
nv       "R66 sh -c 'g\$\"i\"t commit --no-verify'" "$S" "sh -c 'g\$\"i\"t commit --no-verify -m x'"
via_ask  "R72 while((GIT_DIR=0))"                "$S" "bash -c 'while((GIT_DIR=0)); do :; done; git commit -m x'" "with GIT_DIR set"
via_ask  "R72 if((HOME=1))"                      "$S" "bash -c 'if((HOME=1)); then :; fi; git commit -m x'" "with HOME set"
expect   "R72 then(git push --force)"            "$S" "if true; then(git push --force); fi"    deny allow - - -
expect   "R72 true&&!(git push --force)"         "$S" "true&&!(git push --force)"              deny allow - - -
nv       "R72 !(git commit --no-verify)"         "$S" "!(git commit --no-verify -m x)"
via_ask  "R72 x((HOME=1)), a group command word" "$S" "x((HOME=1)); git commit -m x"           "with HOME set"
s_commit "R72 if (( n > 1 )); then commit"       "$S" "if (( n > 1 )); then git commit -m x; fi"
s_commit "R72 while (( i < 3 )); commit"         "$S" "while (( i < 3 )); do i=\$((i+1)); done; git commit -m x"
LONG=""; for ((k = 0; k < 1000; k++)); do LONG+="\$(("; done; LONG+=" git push --force"
timed    "R73 1,000 nested \$((, push --force"   git-hooks-gate "$LONG" "ask"
LONG=""; for ((k = 0; k < 10000; k++)); do LONG+="\$(("; done; LONG+=" git push --force"
timed    "R73 10,000 nested \$((, push --force"  git-hooks-gate "$LONG" "ask"
LONG=""; for ((k = 0; k < 1000; k++)); do LONG+="\$("; done; LONG+=" git push --force"
timed    "R73 1,000 nested \$(, push --force"    git-hooks-gate "$LONG" "ask"
LONG=""; for ((k = 0; k < 10000; k++)); do LONG+="\$("; done; LONG+=" git push --force"
timed    "R73 10,000 nested \$(, push --force"   git-hooks-gate "$LONG" "ask"
via_ask  "R73 10 nested \$( and a commit"        "$S" "\$(\$(\$(\$(\$(\$(\$(\$(\$(\$(git commit -m x))))))))))" "nests eval"
expect   "R67 \$(echo git) push --force"         "$S" "\$(echo git) push --force"              deny allow - - -
expect   "R67 \$(which deploy) push --force (the cost)" "$S" "\$(which deploy) push --force"   deny allow - - -
expect   "R64 sudo \$(which git) push --force"   "$S" "sudo \$(which git) push --force"        deny ask - - -
via_ask  "R64 make -C \$(dirname x) push (the cost)" "$S" "make -C \$(dirname x) push"        "behind make"
# a long script: only the part the tokenizer did not read counts for the budget ask (R74)
L='for f in src/*.ts; do npx eslint "$f"; done'$'\n'
for ((k = 0; k < 700; k++)); do L+="npm run build --workspace=pkg$k && echo \"built pkg$k\""$'\n'; done
timed    "R74 a 700-line script with no git"     git-hooks-gate "$L" "allow"
via_ask  "R74 the script, then push --force"     "$S" "${L}git push --force"                   "longer than the gates read"
expect   "R74 push --force, then the script"     "$S" "git push --force"$'\n'"$L"              deny allow - - -
# 2,497 commands put the tokenizer's stop inside g"i"t: only the word it cuts holds the text git
L='ls *; '; for ((k = 0; k < 2497; k++)); do L+='abcdefgh; '; done; L+='g"i"t push --force'
expect   "R74 the stop cuts g\"i\"t, push --force" "$S" "$L"                                  - ask - - -
# fifth review: the stop also reads the command it cuts (R74). 1,424 commands and an echo of 13
# words put the stop after `git` of the push, 12 words after `git commit`, 9 words read it all
L=''; for ((k = 0; k < 1424; k++)); do L+="echo step $k; "; done; L+="echo"
P=''; for ((k = 0; k < 13; k++)); do P+=" x"; done
expect   "R74 the stop cuts git push origin main --force" "$S" "$L$P; git push origin main --force" deny ask - - -
via_ask  "R74 the stop cuts git push, the reason" "$S" "$L$P; git push origin main --force"  "longer than the gates read"
expect   "R74 the stop cuts an open ls, no git"  "$S" "$L$P; ls -la origin main --force"      allow allow - - -
P=''; for ((k = 0; k < 12; k++)); do P+=" x"; done
via_ask  "R74 the stop cuts git commit -m x --no-verify" "$S" "$L$P; git commit -m x --no-verify" "longer than the gates read"
P=''; for ((k = 0; k < 9; k++)); do P+=" x"; done
expect   "R74 the push read before the stop"     "$S" "$L$P; git push origin main --force"    deny - - - -
# a long $'…', group or brace word after a force push: the security gate denies it (R88), since the
# fifteenth review by the text match for a command the parser did not read to the end (R89)
X=''; for ((k = 0; k < 30000; k++)); do X+='a'; done
timed    "R88 a push, then \$'…' of 30,000 a"      security-gate "git push --force origin x; echo \$'$X'" "deny"
timed    "R88 a push, then \$'…' of 30,000 a: hooks" git-hooks-gate "git push --force origin x; echo \$'$X'" "ask"
timed    "R88 a push, then x(…) of 30,000 a"       security-gate "git push --force origin x; echo x($X)" "deny"
X=''; for ((k = 0; k < 16000; k++)); do X+='\x61'; done
timed    "R88 a push, then \$'…' of 16,000 \\x61"   security-gate "git push --force origin x; echo \$'$X'" "deny"
X=''; for ((k = 0; k < 2000; k++)); do X+='\u''0061'; done   # a \u escape of a each, which _gc_ansi reads
timed    "R88 a push, then \$'…' of 2,000 \\u0061"  security-gate "git push --force origin x; echo \$'$X'" "deny"
X=''; for ((k = 0; k < 8999; k++)); do X+='a,'; done
timed    "R88 a push, then a list of 9,000 words"  security-gate "git push --force origin x; echo {${X}a}" "deny"
# fifteenth review: once the budget ran out (bit 2), the security gate matches the text per part for
# git, later push, then --force, a cluster with f, --mirror or a +refspec (R89, R90)
X=''; for ((k = 0; k < 30000; k++)); do X+='a'; done
Y=''; for ((k = 0; k < 1799; k++)); do Y+='a,'; done
expect   "R89 a push, then {1,800 words}\$'…' of 30,000 a" "$S" "git push --force origin x; echo {${Y}a}\$'$X'" deny ask - - -
O=''; for ((k = 0; k < 30000; k++)); do O+='{'; done
expect   "R89 a push, then \${ and 30,000 {"     "$S" "git push --force origin x; echo \${$O"   deny ask - - -
Y=''; for ((k = 0; k < 30000; k++)); do Y+='['; done
expect   "R89 a push, then \$[ and 30,000 ["     "$S" "git push --force origin x; echo \$[$Y"   deny ask - - -
L=''; for ((k = 0; k < 2000; k++)); do L+="echo step $k; "; done
expect   "R89 \$(a push; 2,000 echo step N;)"    "$S" "echo \$(git push --force origin x; $L)"  deny ask - - -
expect   "R89 \"\$(a push; 2,000 echo step N;)\"" "$S" "echo \"\$(git push --force origin x; $L)\"" deny ask - - -
Y=''; for ((k = 0; k < 16000; k++)); do Y+='a'; done
expect   "R89 \$(a push; \$'…' of 16,000 a)"     "$S" "echo \$(git push --force origin x; \$'$Y')" deny ask - - -
SP="; echo \${$O"   # spends the budget after the push
expect   "R89 spent budget, push -f"             "$S" "git push -f origin x$SP"                 deny ask - - -
expect   "R89 spent budget, push -uf"            "$S" "git push -uf origin x$SP"                deny ask - - -
expect   "R89 spent budget, push --mirror"       "$S" "git push --mirror origin$SP"             deny ask - - -
expect   "R89 spent budget, push +main"          "$S" "git push origin +main$SP"                deny ask - - -
expect   "R89 spent budget, --force-with-lease"  "$S" "git push --force-with-lease origin x$SP" allow ask - - -
expect   "R89 spent budget, push -u; rm -f x"    "$S" "git push -u origin feat; rm -f x$SP"     allow ask - - -
expect   "R89 spent budget, --force in another part" "$S" "git push origin main; echo --force$SP" allow ask - - -
expect   "R89 spent budget, no push"             "$S" "ls$SP"                                   allow ask - - -
expect   "R89 spent budget, push --force in a heredoc (the cost)" "$S" "cat <<'EOF'"$'\n'"git push --force"$'\n'"EOF"$'\n'"echo \${$O" deny ask - - -
expect   "R89 spent budget, g\"i\"t push --force" "$S" "g\"i\"t push --force origin x$SP"        allow ask - - -
expect   "R89 spent budget, /usr/bin/git push --force" "$S" "/usr/bin/git push --force origin x$SP" deny ask - - -
expect   "R89 spent budget, git.exe push --force" "$S" "git.exe push --force origin x$SP"        deny ask - - -
expect   "R89 spent budget, push \\ and --force on the next line" "$S" "git push \\"$'\n'"  --force origin x$SP" deny ask - - -
expect   "R89 spent budget, push \\ -u, then rm -f x" "$S" "git push origin feat \\"$'\n'"  -u"$'\n'"rm -f x$SP" allow ask - - -
# sixteenth review: a word also ends at < and >, as the shell ends it there
expect   "R89 spent budget, push -f>/dev/null"   "$S" "git push -f>/dev/null$SP"                deny ask - - -
expect   "R89 spent budget, push --force>/tmp/o" "$S" "git push --force>/tmp/o$SP"              deny ask - - -
expect   "R89 spent budget, push +main>/dev/null" "$S" "git push origin +main>/dev/null$SP"     deny ask - - -
expect   "R89 spent budget, push >/dev/null; rm -f x" "$S" "git push origin feat >/dev/null; rm -f x$SP" allow ask - - -
expect   "R89 spent budget, push of release-\$(date +%F) (the cost)" "$S" "git push origin \"release-\$(date +%F)\"$SP" deny ask - - -
# seventeenth review: a redirect operator with & is read as a space, so the split does not cut there,
# and a redirect character (< or >) ends a word
expect   "R89 spent budget, push >&2 --force"    "$S" "git push >&2 --force origin x$SP"        deny ask - - -
expect   "R89 spent budget, push 2>&1 -f"        "$S" "git push 2>&1 -f origin x$SP"            deny ask - - -
expect   "R89 spent budget, push &>/dev/null --force" "$S" "git push &>/dev/null --force$SP"    deny ask - - -
expect   "R89 spent budget, push <&0 -f"         "$S" "git push <&0 -f$SP"                      deny ask - - -
expect   "R89 spent budget, push >&- --mirror"   "$S" "git push origin x >&- --mirror$SP"       deny ask - - -
expect   "R89 spent budget, push -f<<<x"         "$S" "git push -f<<<x$SP"                      deny ask - - -
expect   "R89 spent budget, push 2>&1 | tail; rm -f x" "$S" "git push origin feat 2>&1 | tail; rm -f x$SP" allow ask - - -
expect   "R89 spent budget, -c user.name=\"A & B\" push --force (the cost)" "$S" "git -c user.name=\"A & B\" push --force$SP" allow ask - - -
# fifteenth review: round 14's stops at the reserve are reverted, so these long words without git
# get no decision again
X=''; for ((k = 0; k < 15000; k++)); do X+='a'; done
expect   "R74 \$'…' of 15,000 a, no git"         "$S" "echo \$'$X'"                            - allow - - -
expect   "R74 x(…) of 15,000 a, no git"          "$S" "echo x($X)"                             - allow - - -
X=''; for ((k = 0; k < 2799; k++)); do X+='a,'; done
expect   "R74 a list of 2,800 words, no git"     "$S" "echo {${X}a}"                           - allow - - -
# the = and .exe cuts of _gc_is read the word's ends by offset. With either old pattern removal
# back each row took 9 seconds, the parse with both 16.6
X=$(head -c 600000 /dev/zero | tr '\0' a)
timed    "R90 python3 -c of 600 KB, push --force" security-gate  "python3 -c '$X'; git push --force" "deny"
timed    "R90 python3 -c of 600 KB: hooks"        git-hooks-gate "python3 -c '$X'; git push --force" "allow"
# the brace test of _gc_end is linear: the glob 1*{*[,.]*}* took about 14 seconds at each gate for 3,500 copies of {a, (R91)
X=''; for ((k = 0; k < 3500; k++)); do X+='{a,'; done
timed    "R91 a push, then 3,500 {a,"             security-gate  "git push --force origin main; : $X" "deny"
timed    "R91 a push, then 3,500 {a,: hooks"      git-hooks-gate "git push --force origin main; : $X" "allow"
X=''; for ((k = 0; k < 35000; k++)); do X+='{a,'; done
timed    "R91 a push, then 35,000 {a,"            security-gate  "git push --force origin main; : $X" "deny"
timed    "R91 a push, then 35,000 {a,: hooks"     git-hooks-gate "git push --force origin main; : $X" "allow"
# a ( right after any reserved word of bash or zsh opens a subshell or arithmetic (R72)
expect   "R72 case x in(x) git push --force"     "$S" "case x in(x) git push --force;; esac"   deny allow - - -
expect   "R72 for((…)) { git push --force; }"    "$S" "for((i=0;i<1;i++)) { git push --force; }" deny allow - - -
expect   "R72 coproc(git push --force)"          "$S" "coproc(git push --force)"               deny allow - - -
expect   "R72 select((x)) git push --force"      "$S" "select((x)) git push --force"           deny allow - - -
expect   "R72 repeat(1) git push --force (zsh)"  "$S" "repeat(1) git push --force"             deny allow - - -
s_commit "R72 for((…)); echo; commit"            "$S" "for((i=0;i<3;i++)); do echo \$i; done; git commit -m x"
s_commit "R67 ls *.@(js|ts) && commit"           "$S" "ls *.@(js|ts) && git commit -m x"
s_commit "R67 ls src/*(N) && commit"             "$S" "ls src/*(N) && git commit -m x"
s_commit "R67 echo foo(bar) && commit"           "$S" "echo foo(bar) && git commit -m x"
# the pre-filter reads the text with quotes, backslashes and $ taken out (R66)
expect   "R66 bash -c \"g\\\$\\\"i\\\"t push --force\"" "$S" 'bash -c "g\$\"i\"t push --force"' deny allow - - -
expect   "R66 eval \"g\\\$\\\"i\\\"t push --force\""    "$S" 'eval "g\$\"i\"t push --force"'    deny allow - - -
expect   "R66 sudo bash -c \"g\\\$\\\"i\\\"t …\""        "$S" 'sudo bash -c "g\$\"i\"t push --force"' deny ask - - -
nv       "R66 bash -c \"g\\\$\\\"i\\\"t commit --no-verify\"" "$S" 'bash -c "g\$\"i\"t commit --no-verify -m x"'
expect   "R66 echo \"\$HOME is set\" && ls"      "$S" 'echo "$HOME is set" && ls'              allow allow - - -
# a shell word behind an unread command takes the next -c as a script, also for rg -t sh (R13)
expect   "R13 rg -t sh -c 'git push --force' (the cost)" "$S" "rg -t sh -c 'git push --force' claude" deny ask - - -
nv       "R13 rg --type sh -c 'git commit --no-verify' (the cost)" "$S" "rg --type sh -c 'git commit --no-verify' ."
expect   "R13 rg -c -t sh 'git push --force'"    "$S" "rg -c -t sh 'git push --force' claude"  allow allow - - -
expect   "R13 rg -c --type sh 'git commit --no-verify'" "$S" "rg -c --type sh 'git commit --no-verify' ." allow allow - - -
# \', \" and \? in $'…' are the plain character (R56)
expect   "R56 bash -c \$'git push \\'--force\\''" "$S" "bash -c \$'git push \\'--force\\''"     deny allow - - -
expect   "R56 env -S \$'git push \\'--force\\''"  "$S" "env -S \$'git push \\'--force\\''"      deny ask - - -
expect   "R56 bash -c \$'git push \\\"--force\\\"'" "$S" "bash -c \$'git push \\\"--force\\\"'" deny allow - - -
s_commit "R56 echo \$'it\\'s \\\\ fine'"          "$S" "echo \$'it\\'s \\\\ fine'; git commit -m x"
# sixth review: an unclosed ${ or $[ ends no parse, and the parser prints nothing (R77)
# quiet <label> <command>: the parser writes nothing to stderr
quiet() {
  local e; e=$( ( source "$SCRIPTS/_git-cmd.sh"; gc_parse "$2" "$S" ) 2>&1 >/dev/null )
  if [ -z "$e" ]; then PASS=$((PASS + 1)); else FAIL=$((FAIL + 1)); printf 'FAIL  %s: stderr %s\n' "$1" "${e:0:80}"; fi
}
expect   "R77 git push --force, then echo \${"    "$S" "git push --force"$'\n'"echo \${"        deny allow - - -
expect   "R77 bash -c 'echo \${'; push --force"  "$S" "bash -c 'echo \${'; git push --force"    deny allow - - -
expect   "R77 git push --force \${"              "$S" "git push --force \${"                   deny allow - - -
expect   "R77 git push --force \$["              "$S" "git push --force \$["                   deny allow - - -
nv       "R77 commit --no-verify; echo \$["      "$S" "git commit --no-verify -m x; echo \$["
s_commit "R77 echo \${; commit"                  "$S" "echo \${; git commit -m x"
s_commit "R77 echo \$'\\x'; commit"              "$S" "echo \$'\\x'; git commit -m x"
quiet    "R77 git push --force \${ is quiet"     "git push --force \${"
quiet    "R77 echo \$[ is quiet"                 "git commit -m x; echo \$["
quiet    "R77 \$'\\x' is quiet"                  "echo \$'\\x'; git commit -m x"
# a commit cut off at the budget: the commit gates fail closed in the session's repo (R78 to R80).
# R has unreviewed code, a .DS_Store and failing tests staged
L=''; for ((k = 0; k < 1424; k++)); do L+="echo step $k; "; done; L+="echo"
P=''; for ((k = 0; k < 13; k++)); do P+=" x"; done
expect   "R78 the stop cuts git commit -m x"     "$R" "$L$P; git commit -m x"                  allow ask ask deny "$PRE"
expect   "R80 the stop cuts a push, no commit"   "$R" "$L$P; git push origin main --force"     deny ask allow allow allow
L2='for f in src/*.ts; do npx eslint "$f"; done'$'\n'
for ((k = 0; k < 700; k++)); do L2+="npm run build --workspace=pkg$k && echo \"built pkg$k\""$'\n'; done
expect   "R80 a 700-line script, then a push"    "$R" "${L2}git push --force"                  - - allow allow allow
expect   "R80 a 700-line script, no git"         "$R" "$L2"                                    - - allow allow allow
# seventh review: an unclosed $[ or ${ repeated inside "…" stays within the budget (R81)
X=''; for ((k = 0; k < 8000; k++)); do X+='$['; done
timed    "R81 8,000 \$[ in \"…\", push --force"   git-hooks-gate "echo \"$X\"; git push --force" "ask"
timed    "R81 8,000 \$[ in \"…\": security gate"  security-gate "echo \"$X\"; git push --force" "allow|ask|deny"
timed    "R81 8,000 \$[ in \"…\", commit: review" review-gate "echo \"$X\"; git commit -m x" "deny" "$R"
timed    "R81 a push, then 8,000 \$[ in \"…\""     security-gate "git push --force; echo \"$X\"" "deny"
X=''; for ((k = 0; k < 8000; k++)); do X+='$[1+'; done
timed    "R81 8,000 \$[1+ in \"…\", push --force" git-hooks-gate "echo \"$X\"; git push --force" "ask"
# <open> <gate> <decision>: ${, $( and $(( spend the budget or the depth, ` and $' are read whole
for o in '${ git-hooks-gate ask' '$( git-hooks-gate ask' '$(( git-hooks-gate ask' '` security-gate deny' "\$' security-gate deny"; do
  read -r o g d <<< "$o"
  X=''; for ((k = 0; k < 8000; k++)); do X+=$o; done
  timed  "R81 8,000 $o in \"…\", push --force"   "$g" "echo \"$X\"; git push --force" "$d"
done
X=''; for ((k = 0; k < 8000; k++)); do X+='a b '; done
timed    "R81 a push, then an open backtick"     security-gate "git push --force; echo \`$X" "deny"
X=''; for ((k = 0; k < 1000; k++)); do X+='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'; done
timed    "R81 100 KB in backticks, push --force" security-gate "echo \`$X\`; git push --force" "deny"
X='cat'; for ((k = 0; k < 2400; k++)); do X+=' <<a'; done; X+=$'\n'
for ((k = 0; k < 2400; k++)); do X+=$'x\na\n'; done
timed    "R81 2,400 heredocs, then a push"       git-hooks-gate "${X}git push --force" "ask"
s_commit "R81 closed \$[ ], \${ } and \` \` in \"…\"" "$S" "echo \"\$[1+2] \${x:-y} \`date\`\"; git commit -m x"
# a cut commit spelled with a backslash or quotes (R82)
expect   "R82 the stop cuts git c\\ommit -m x"   "$R" "$L$P; git c\\ommit -m x"                allow ask ask deny "$PRE"
expect   "R82 the stop cuts git commi\\t -m x"   "$R" "$L$P; git commi\\t -m x"                - - - deny -
expect   "R82 the stop cuts git com\"\"mit -m x" "$R" "$L$P; git com\"\"mit -m x"              - - - deny -
expect   "R82 the stop cuts git co\"mm\"it -m x" "$R" "$L$P; git co\"mm\"it -m x"              - - - deny -
expect   "R82 the stop cuts echo \"com\" \"mit\"" "$R" "$L$P; echo \"com\" \"mit\""            - - allow allow allow
# a command word with a group and a git word next: also read as behind an unread command (R83)
expect   "R83 ./do(1) git push --force"          "$S" "./do(1) git push --force"               deny ask - - -
via_ask  "R83 nice(1) git push --force"          "$S" "nice(1) git push --force"               "behind nice?1?"
expect   "R83 foo(bar) git commit -m x"          "$R" "foo(bar) git commit -m x"               - ask - deny -
nv       "R83 x(1) git commit --no-verify"       "$S" "x(1) git commit --no-verify -m x"
expect   "R83 x(1) git status"                   "$S" "x(1) git status"                        allow allow - - -
expect   "R83 git(N) status"                     "$S" "git(N) status"                          allow allow - - -
# -p on an export command prints and sets nothing (R84)
s_commit "R84 declare -p HOME; commit"           "$S" "declare -p HOME; git commit -m x"
s_commit "R84 export -p; commit"                 "$S" "export -p; git commit -m x"
s_commit "R84 typeset -p PATH; commit"           "$S" "typeset -p PATH; git commit -m x"
s_commit "R84 readonly -p; commit"               "$S" "readonly -p; git commit -m x"
via_ask  "R84 declare -px HOME=/x; commit"       "$S" "declare -px HOME=/x; git commit -m x"   "with HOME set"
via_ask  "R84 export -p HOME=/x; commit"         "$S" "export -p HOME=/x; git commit -m x"     "with HOME set"
via_ask  "R84 local -p HOME=/x; commit"          "$S" "local -p HOME=/x; git commit -m x"      "with HOME set"
via_ask  "R84 export -pn HOME; commit"           "$S" "export -pn HOME; git commit -m x"       "with HOME set"
# bash's export -p NAME exports NAME, and the gates give a lone export -p GIT_DIR no decision, as on main
s_commit "R84 export -p GIT_DIR; commit"         "$S" "export -p GIT_DIR; git commit -m x"
via_ask  "R84 bash -c GIT_DIR=/g; export -p"     "$S" "bash -c 'GIT_DIR=/g; export -p GIT_DIR; git commit -m x'" "with GIT_DIR set"
# with an assignment in front of the command word the names after -p are read as changed (R86)
via_ask  "R86 GIT_DIR=/g export -p GIT_DIR; commit" "$S" "GIT_DIR=/g export -p GIT_DIR; git commit -m x"  "with GIT_DIR set"
via_ask  "R86 HOME=/tmp export -p HOME; commit"  "$S" "HOME=/tmp export -p HOME; git commit -m x"       "with HOME set"
via_ask  "R86 bash -c GIT_DIR=/g export -p"      "$S" "bash -c 'GIT_DIR=/g export -p GIT_DIR >/dev/null; git commit -m x'" "with GIT_DIR set"
s_commit "R86 GIT_DIR=/g export -p; commit"       "$S" "GIT_DIR=/g export -p; git commit -m x"
via_ask  "R86 GIT_DIR=/g export -p FOO; commit"  "$S" "GIT_DIR=/g export -p FOO; git commit -m x"   "with FOO"
via_ask  "Review 10 local - ; set -e; commit"    "$S" "f() { local -; set -e; git commit -m x; }; f" "with - se"
# case arms named PATH or HOME are read as changes of those names: one needless ask, as ruled in Review 9
via_ask  "Review 9 case arms PATH and HOME ask"  "$S" "case \"\$v\" in PATH) echo p;; HOME) echo h;; esac; git commit -m x" "with PATH"
# a brace word over 256 expansions reads the rest: no cut commit (R85)
X='mkdir -p app/{components,hooks,utils,services}/{auth,user,admin,settings}/{tests,stories,styles,types}/{index,main,helpers,constants,types} && echo "ready to commit"'
expect   "R85 mkdir of 320 folders, echo commit" "$R" "$X"                                     - ask allow allow allow
via_ask  "R85 mkdir of 320 folders, the reason"  "$S" "$X"                                     "longer than the gates read"
reason_holds "R58 a spent budget claims no git text" "$(gate_reason "$S" "$X")" "changes the environment of one"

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
expect "R79 review in R, the stop cuts a commit" "$R" "$L$P; git commit -m x"              - - - allow -

# ── .NET: dotnet test runs in the solution folder above each staged C#/MSBuild file ──
# D keeps its solutions one level down (like the template's src/backend), in two folders.
# A stub dotnet reads stdin (as a build or test host may), logs the folder it ran in and
# its arguments, prints a stack frame and a Windows path, and exits with $DOTNET_STUB_EXIT.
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
reason_has() {  # reason_has <label> <cwd> <command> <text>...: the deny reason holds each text, no stack frame
  local label=$1 out t; out=$(cd "$2" && jq -nc --arg c "$3" --arg d "$2" \
    '{session_id:"test",cwd:$d,hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}' \
    | bash "$SCRIPTS/pre-commit-checks.sh" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecisionReason')
  shift 3; rm -f "$T/dotnet-ran"
  for t in "$@"; do
    case $out in *"$t"*) PASS=$((PASS + 1)) ;; *) FAIL=$((FAIL + 1)); printf 'FAIL  %s: reason lacks %s:\n%s\n' "$label" "$t" "$out" ;; esac
  done
  case $out in *"at Probe.Fails"*) FAIL=$((FAIL + 1)); echo "FAIL  $label: stack frame kept in the reason" ;; *) PASS=$((PASS + 1)) ;; esac
}
echo 'class A { int b; }' > "$D/backend/App/A.cs"
export DOTNET_STUB_EXIT=1
expect "D: commit -am, tests fail"          "$D" "git commit -am x"                        - - - - deny
ran_in "D: commit -am, tests fail" "$D/backend"
reason_has "D: reason names folder and test" "$D" "git commit -am x" "dotnet test failed in backend:" "Failed Probe_fails" 'C:\Dev\tests\X.cs(3,1)'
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

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
