#!/bin/bash
# Real git commits and pushes against the plugin's git hooks (git-hooks/), in throwaway
# repos whose global config points core.hooksPath at that folder, then the installer's
# git-hooks step with a throwaway HOME. Checks exit codes and stderr.
#   bash claude/plugins/kitsune/tests/git-hooks.test.sh
HOOKS="$(cd "$(dirname "$0")/../git-hooks" && pwd)"
KITSUNE="$(cd "$(dirname "$0")/../../../.." && pwd)"
T=$(mktemp -d "${TMPDIR:-/tmp}/kitsune-git-hooks.XXXXXX")
trap 'rm -rf "$T"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$T/gitconfig"
git config --file "$T/gitconfig" core.hooksPath "$HOOKS"
git config --file "$T/gitconfig" init.defaultBranch main
git config --file "$T/gitconfig" advice.detachedHead false
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
# A case that needs a locale names it on its own command. The one this suite was started with is no input:
# the hooks hand a set LC_ALL on to the repo's own hook, so the cases that expect it unset failed under one.
unset LC_ALL
PASS=0; FAIL=0

# The secret literals are built at run time so this file does not trip the secret scan.
TOKEN=$(printf '%s%s' ghp_ abcdefghijklmnopqrstuvwxyz0123)
AWSKEY=$(printf '%s%s' AKIA ABCDEFGHIJKLMNOP)
AWSSECRET=$(printf '%s%s' 'aws_secret_access_key = "' 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJ0123"')
SKKEY=$(printf '%s%s' 'key = "sk-' 'abcdefghijklmnopqrstuvwx"')
STRIPE=$(printf '%s%s' sk_live_ abcdefghijklmnopqrstuvwx)
SLACK=$(printf '%s%s' xoxb- 1234567890ab)
PRIVKEY=$(printf '%s%s' '-----BEGIN RSA PRIV' 'ATE KEY-----')
CONN=$(printf '%s%s' 'postgres://' 'user:pw@db.example/app')
LITERAL=$(printf '%s%s' 'pass' 'word = "abcdefghijklmn"')

ok()  { PASS=$((PASS + 1)); }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n' "$1"; [ -z "${2:-}" ] || printf '%s\n' "$2" | sed 's/^/      /'; }
# fresh: W = a new repo with one clean commit
N=0
fresh() { N=$((N + 1)); W="$T/r$N"; git init -q "$W"; echo r > "$W/README.md"; git -C "$W" add README.md; git -C "$W" commit -qm init; }
# run <git args...>: runs git in W, stderr in ERR, exit code in RC
run() { git -C "$W" "$@" 2>"$T/err" >/dev/null; RC=$?; ERR=$(cat "$T/err"); }
# want <label> pass|fail
want() {
  local got=pass; [ "$RC" = 0 ] || got=fail
  if [ "$got" = "$2" ]; then ok; else bad "$1: want $2, got $got" "$ERR"; fi
}
has()   { case $ERR in *"$2"*) ok ;; *) bad "$1: stderr lacks $2" "$ERR" ;; esac; }
lacks() { case $ERR in *"$2"*) bad "$1: stderr holds $2" "$ERR" ;; *) ok ;; esac; }
# commit_file <label> pass|fail <file> <content>: in a fresh repo, add the file and commit
commit_file() {
  fresh; mkdir -p "$(dirname "$W/$3")"; printf '%s\n' "$4" > "$W/$3"
  run add -f -- "$3"; run commit -qm x; want "$1" "$2"
}

# ── R1 to R4: file names ──
for f in .env .env.local sub/.env.production; do
  commit_file "R1 commit $f" fail "$f" 'A=1'; has "R1 names $f" "$f"
done
for f in .env.example .env.sample.local app/.env.template; do commit_file "R2 commit $f" pass "$f" 'A=1'; done
# the exception reads the file name only: a folder name with one of the words excepts nothing (R2)
for f in deploy.example.d/.env a.sample/b.dist/.env.local; do
  commit_file "R2 commit $f" fail "$f" 'A=1'; has "R2 names $f" "staged: $f ("
done
# a line break in the name does not split it into an excepted line (R2, R79)
commit_file "R2 commit .env.example<LF>x" fail ".env.example
x" 'A=1'; has "R2 names .env.example<LF>x with \\n" 'staged: .env.example\nx ('
for f in key.pem id_rsa; do commit_file "R3 commit $f" fail "$f" 'k'; has "R3 names $f" "$f"; done
fresh; echo k > "$W/id.pem"; run add -f id.pem; run commit -qm k --no-verify
run rm -q id.pem; run commit -qm rm; want "R4 delete id.pem" pass
# the first commit of a repo has no HEAD, the scan still sees every file
N=$((N + 1)); W="$T/r$N"; git init -q "$W"; echo 'A=1' > "$W/.env"
run add -f .env; run commit -qm first; want "first commit of a repo with .env" fail

# ── R5, R6, R14, R15: one finding ──
commit_file "R5 token on line 3" fail f.js "$(printf 'a\nb\nconst t = "%s"' "$TOKEN")"
has "R5 file and line" "f.js:3"; has "R5 pattern name" "GitHub-token"; lacks "R6 no matched text" "$TOKEN"
LAST=$(printf '%s\n' "$ERR" | tail -1)
case $LAST in *"--no-verify"*) ok ;; *) bad "R15 last line names --no-verify" "$ERR" ;; esac
commit_file "R14 clean commit" pass ok.js 'const a = 1'
[ -z "$ERR" ] && ok || bad "R14 clean commit prints nothing" "$ERR"

# ── R7: every pattern, each on a line of its own ──
commit_file "R7 every pattern" fail all.txt "$(printf '%s\n' "$AWSKEY" "$AWSSECRET" "$TOKEN" "$SKKEY" "$STRIPE" "$SLACK" "$PRIVKEY" "$CONN" "$LITERAL")"
for p in all.txt:1 AWS-key all.txt:2 AWS-secret GitHub-token 'API-key(sk-)' Stripe-key Slack-token private-key conn-string-with-creds all.txt:9 hardcoded-credential-literal; do
  has "R7 $p" "$p"
done

# ── R8, R56: the credential literal ──
commit_file "R8 literal alone" fail c.js "$LITERAL"
fresh; printf '%s\n' "$LITERAL" > "$W/c.js"; echo 'const u = process.env.URL' > "$W/d.js"
run add c.js d.js; run commit -qm x; want "R8 literal with process.env in the commit" pass
commit_file "R56 single quotes" fail c.js "$(printf '%s%s' 'pass' "word = 'abcdefghijklmn'")"
commit_file "R56 value with x, 2 and 7" fail c.js "$(printf '%s%s' 'sec' 'ret: "x2x7x2x7x2x7x"')"
commit_file "R56 value of 11 characters" pass c.js "$(printf '%s%s' 'pass' 'word = "abcdefghijk"')"

# ── R9: sk- only at the start of a word ──
commit_file "R9 task-management slug" pass notes.md 'see task-management-system-design-notes'
commit_file "R9 sk- key" fail k.js "$SKKEY"; has "R9 sk- key named" 'API-key(sk-)'

# ── R10: only added lines ──
fresh; printf 'a\n%s\nb\n' "$TOKEN" > "$W/t.js"; run add t.js; run commit -qm t --no-verify
echo c >> "$W/t.js"; run add t.js; run commit -qm c; want "R10 unchanged token line" pass
printf 'a\nb\nc\n' > "$W/t.js"; run add t.js; run commit -qm rm; want "R10 removed token line" pass

# ── R11 to R13: what the commit takes ──
fresh; echo 'x' > "$W/clean.js"; echo 'y' > "$W/other.js"; run add .; run commit -qm base
printf 'const t = "%s"\n' "$TOKEN" >> "$W/other.js"
run commit -qam x; want "R12 commit -a takes the token" fail
run add other.js; run commit -qm x; want "R11 git add takes the token" fail
echo 'z' >> "$W/clean.js"; run commit -qm x clean.js; want "R13 commit <path> leaves other.js out" pass

# ── R16: a failing tool passes the commit as not checked ──
mkdir -p "$T/stub"; printf '#!/bin/sh\nexit 1\n' > "$T/stub/awk"; chmod +x "$T/stub/awk"
fresh; printf 'const t = "%s"\n' "$TOKEN" > "$W/f.js"; run add f.js
OLD_PATH=$PATH; PATH="$T/stub:$PATH"; run commit -qm x; PATH=$OLD_PATH
want "R16 awk fails" pass; has "R16 says not checked" "not checked"

# a grep that fails (exit 2) is "could not scan", not "no match": both the pattern greps and the name checks
mkdir -p "$T/stubgrep"; printf '#!/bin/sh\nexit 2\n' > "$T/stubgrep/grep"; chmod +x "$T/stubgrep/grep"
fresh; printf 'const t = "%s"\n' "$TOKEN" > "$W/f.js"; run add f.js
PATH="$T/stubgrep:$PATH"; run commit -qm x; PATH=$OLD_PATH
want "R16 grep fails" pass; has "R16 grep fails says not checked" "not checked"
fresh; echo 'A=1' > "$W/.env"; run add -f .env
PATH="$T/stubgrep:$PATH"; run commit -qm x; PATH=$OLD_PATH
want "R16 grep fails on the name checks" pass; has "R16 grep fails on names says not checked" "not checked"
# a finding made before a tool failed still fails the commit (R74)
fresh; echo 'A=1' > "$W/.env"; run add -f .env
PATH="$T/stub:$PATH"; run commit -qm x; PATH=$OLD_PATH
want "R74 .env staged, then awk fails" fail; has "R74 the finding is printed" ".env file staged: .env"
has "R74 the part not checked is named" "not checked"
LAST=$(printf '%s\n' "$ERR" | tail -1)
case $LAST in *"--no-verify"*) ok ;; *) bad "R74 ends with the --no-verify line" "$ERR" ;; esac

# the scan reads bytes, whatever the user's locale: a byte that is not valid UTF-8 (Latin-1 é)
# anywhere in the staged diff does not stop it (R75)
LATIN=$(printf '\351')
fresh; printf 'k = "caf%s %s"\n' "$LATIN" "$AWSKEY" > "$W/lat.txt"; run add lat.txt
LC_ALL=en_US.UTF-8 run commit -qm x; want "R75 UTF-8 locale, Latin-1 byte and key on one line" fail
has "R75 same line, finding named" "lat.txt:1  AWS-key"
fresh; printf 'caf%s\n' "$LATIN" > "$W/a.txt"; printf 'k = "%s"\n' "$AWSKEY" > "$W/b.txt"; run add a.txt b.txt
LC_ALL=en_US.UTF-8 run commit -qm x; want "R75 UTF-8 locale, Latin-1 in a.txt, key in b.txt" fail
has "R75 two files, finding named" "b.txt:1  AWS-key"
fresh; printf 'caf%s\nok\n' "$LATIN" > "$W/c.txt"; run add c.txt; run commit -qm c --no-verify
printf 'ok\nx = "%s"\n' "$TOKEN" > "$W/c.txt"; run add c.txt
LC_ALL=en_US.UTF-8 run commit -qm x; want "R75 UTF-8 locale, Latin-1 on a removed line, token added" fail
has "R75 removed line, finding named" "c.txt:2  GitHub-token"
# UTF-8 names and text still read right under LC_ALL=C
fresh; printf 'grüße\nœuvre = "%s"\n' "$TOKEN" > "$W/größe.js"; run add .
LC_ALL=en_US.UTF-8 run commit -qm x; want "R75 UTF-8 name and text next to a key" fail
has "R75 UTF-8 name, file and line" "größe.js:2  GitHub-token"
# the repo's own pre-commit runs under the user's locale, not the scan's
fresh; printf '#!/bin/sh\necho "${LC_ALL-unset}" > "%s/own-locale"\n' "$T" > "$W/.git/hooks/pre-commit"; chmod +x "$W/.git/hooks/pre-commit"
echo a > "$W/a.js"; run add a.js; LC_ALL=en_US.UTF-8 run commit -qm a
[ "$(cat "$T/own-locale" 2>/dev/null)" = en_US.UTF-8 ] && ok || bad "the repo's own pre-commit gets the user's LC_ALL" "$(cat "$T/own-locale" 2>/dev/null)"
echo b > "$W/b.js"; run add b.js; (unset LC_ALL; run commit -qm b)
[ "$(cat "$T/own-locale" 2>/dev/null)" = unset ] && ok || bad "the repo's own pre-commit gets LC_ALL unset when it was" "$(cat "$T/own-locale" 2>/dev/null)"

# a staged .env or key file is found next to another staged file (the -z stream keeps its names apart)
fresh; echo 'A=1' > "$W/.env"; mkdir "$W/src"; echo ok > "$W/src/x.ts"; run add -f .env src/x.ts; run commit -qm x
want ".env next to src/x.ts" fail; has ".env next to src/x.ts names .env" "staged: .env ("
fresh; echo k > "$W/a.pem"; echo ok > "$W/b.txt"; run add a.pem b.txt; run commit -qm x
want "key file next to another file" fail; has "key file next to another file names it" "key file staged: a.pem"
fresh; echo k > "$W/zz.txt"; echo k > "$W/sub.p12"; echo k > "$W/y.txt"; run add .; run commit -qm x
want "key file between two others" fail; has "key file between two others names it" "key file staged: sub.p12"

# the environment exception reads the added text, not the file name
fresh; mkdir -p "$W/pkg/getenv"; echo 'package u' > "$W/pkg/getenv/u.go"; printf '%s\n' "$LITERAL" > "$W/config.js"
run add .; run commit -qm x; want "R8 a path named getenv does not switch the check off" fail
has "R8 getenv path, finding named" "hardcoded-credential-literal"

# files git treats as binary are not scanned: named in one not-checked line, the commit passes
fresh; echo '* -diff' > "$W/.gitattributes"; printf 'k: %s\n' "$AWSKEY" > "$W/cfg.yml"; run add .; run commit -qm x
want "R78 a key in a -diff file passes" pass; has "R78 the -diff file is named not checked" "not checked, git treats them as binary: .gitattributes, cfg.yml"
fresh; echo '*.json binary' > "$W/.gitattributes"; printf '{"k":"%s"}\n' "$AWSKEY" > "$W/c.json"; run add .; run commit -qm x
want "R78 a key in a binary-marked file passes" pass; has "R78 the binary-marked file is named" "c.json"; has "R78 binary-marked, not checked" "not checked"
fresh; printf 'a\0b\nk = %s\n' "$AWSKEY" > "$W/t.txt"; run add t.txt; run commit -qm x
want "R78 a key in a file with a NUL byte passes" pass; has "R78 the NUL file is named not checked" "1 file(s) not checked, git treats them as binary: t.txt"
fresh; for i in 1 2 3 4 5 6 7; do printf '\0img%d' "$i" > "$W/i$i.png"; done; run add .; run commit -qm x
want "R79 seven binary files pass" pass
[ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && ok || bad "R79 seven binary files print one line" "$ERR"
has "R79 count, five names and the rest" "7 file(s) not checked, git treats them as binary: i1.png, i2.png, i3.png, i4.png, i5.png and 2 more"
lacks "R79 the sixth name is not printed" "i6.png"
fresh; printf '\0x' > "$W/$(printf 'a\nb.bin')"; printf '\0x' > "$W/$(printf 'c\td.bin')"; run add .; run commit -qm x
[ "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')" = 1 ] && ok || bad "R79 a line break in a binary name prints no second line" "$ERR"
has "R79 a line break shown as \\n" 'a\nb.bin'; has "R79 a tab shown as \\t" 'c\td.bin'
# a tab in a .env or key file name is shown as \t, as in the findings (R79)
TAB=$(printf '\t')
fresh; echo 'A=1' > "$W/.env.${TAB}x"; echo k > "$W/a${TAB}b.pem"; run add -f .; run commit -qm x
want "a tab in a .env and a key file name" fail
has "R79 a tab in a .env name shown as \\t" '.env file staged: .env.\tx ('; has "R79 a tab in a key file name shown as \\t" 'key file staged: a\tb.pem'
case $ERR in *"$TAB"*) bad "a tab in a name is not printed raw" "$ERR" ;; *) ok ;; esac
# a raw 0x01 byte in a name is printed as ?, not as a line break, and still reads as one name (R79)
SOH=$(printf '\001')
fresh; echo 'A=1' > "$W/.env.${SOH}x"; run add -f .; run commit -qm x
want "a 0x01 byte in a .env name" fail; has "R79 a 0x01 byte in a .env name shown as ?" '.env file staged: .env.?x ('
lacks "R79 a 0x01 byte is not shown as a line break" '.env.\nx'
# the .env exception does not take such a name, and a key file name with it is still found
fresh; echo 'A=1' > "$W/.env.example${SOH}x"; echo k > "$W/a${SOH}b.pem"; run add -f .; run commit -qm x
want "a 0x01 byte after .env.example and in a key file name" fail
has "R79 .env.example<0x01>x is not excepted" '.env file staged: .env.example?x ('; has "R79 a 0x01 byte in a key file name shown as ?" 'key file staged: a?b.pem'
fresh; printf '\0x' > "$W/b${SOH}n.bin"; run add .; run commit -qm x
want "a 0x01 byte in a binary name" pass; has "R79 a 0x01 byte in a binary name shown as ?" 'treats them as binary: b?n.bin'
# a USER_* value from the environment is not the user's value for the repo's own hook (R75)
fresh; printf '#!/bin/sh\necho "${GIT_DIFF_OPTS-unset}" > "%s/own-diffopts"\necho "${LC_ALL-unset}" > "%s/own-locale"\n' "$T" "$T" > "$W/.git/hooks/pre-commit"; chmod +x "$W/.git/hooks/pre-commit"
echo a > "$W/a.js"; run add a.js; USER_GIT_DIFF_OPTS=--unified=7 USER_LC_ALL=en_US.UTF-8 run commit -qm a
[ "$(cat "$T/own-diffopts" 2>/dev/null)" = unset ] && ok || bad "R75 an inherited USER_GIT_DIFF_OPTS does not reach the repo's own pre-commit" "$(cat "$T/own-diffopts" 2>/dev/null)"
[ "$(cat "$T/own-locale" 2>/dev/null)" = unset ] && ok || bad "R75 an inherited USER_LC_ALL does not reach the repo's own pre-commit" "$(cat "$T/own-locale" 2>/dev/null)"
# a control character in a name is printed as ?, in the .env, key file, finding and not-checked lines (R79)
CR=$(printf '\r')
fresh; echo 'A=1' > "$W/.env.${CR}e"; echo k > "$W/${CR}k.pem"; printf '%s\n' "$TOKEN" > "$W/${CR}t.js"; printf '\0x' > "$W/${CR}b.bin"
run add -f .; run commit -qm x
want "a carriage return in names, with findings" fail
case $ERR in *"$CR"*) bad "a carriage return in a name is not printed raw" "$(printf '%s\n' "$ERR" | cat -v)" ;; *) ok ;; esac
for l in ".env file staged: .env.?e" "key file staged: ?k.pem" "possible secret: ?t.js:1" "git treats them as binary: ?b.bin"; do
  has "a carriage return in a name shown as ?: $l" "$l"
done
fresh; printf '\0img' > "$W/i.png"; printf 'k = %s\n' "$AWSKEY" > "$W/k.txt"
printf '\0k' > "$W/bin.pem"; run add .; run commit -qm x
want "R80 a binary file next to a key in a text file fails" fail; has "R80 the key is named" "k.txt:1  AWS-key"
has "R80 the binary files are named not checked" "not checked, git treats them as binary: bin.pem, i.png"
has "R80 the name check still runs on a binary file" "key file staged: bin.pem"
LAST=$(printf '%s\n' "$ERR" | tail -1); PREV=$(printf '%s\n' "$ERR" | tail -2 | head -1)
case $LAST in *"--no-verify"*) ok ;; *) bad "R80 ends with the --no-verify line" "$ERR" ;; esac
case $PREV in *"not checked"*) ok ;; *) bad "R80 the not-checked line comes right before the --no-verify line" "$ERR" ;; esac

# ── R17: 2,000 added lines within 2 seconds ──
fresh
i=0; while [ $i -lt 2000 ]; do printf 'const value%d = "line %d of the file"  // password: see config\n' "$i" "$i"; i=$((i + 1)); done > "$W/big.js"
run add big.js; START=$SECONDS; run commit -qm big; ELAPSED=$((SECONDS - START))
want "R17 big commit" pass
[ "$ELAPSED" -lt 2 ] && ok || bad "R17 2,000 lines took ${ELAPSED}s"

# odd file names: a space, a tab, non-ASCII letters, and an added line that starts with ++
fresh; printf 'x\n%s\n' "$TOKEN" > "$W/a b.js"; run add .; run commit -qm x
want "name with a space" fail; has "name with a space" "a b.js:2"
fresh; printf '%s\n' "$TOKEN" > "$W/$(printf 't\tb.js')"; run add .; run commit -qm x
want "name with a tab" fail; has "name with a tab" 't\tb.js:1'
fresh; printf '%s\n' "$TOKEN" > "$W/ü.js"; run add .; run commit -qm x
want "non-ASCII name" fail; has "non-ASCII name" "ü.js:1"
fresh; printf '++ b/fake\n%s\n' "$TOKEN" > "$W/p.txt"; run add .; run commit -qm x
has "line starting with ++ is text" "p.txt:2"

# the patterns read the text, not the file name: a clean file named like a key passes,
# a key in its text still fails and is reported by name and line
commit_file "a clean file named like a key" pass docs/sk-learn-integration-guide.md "$(printf 'hello\nworld')"
fresh; mkdir -p "$W/docs"; printf 'hello\n%s\n' "$SKKEY" > "$W/docs/sk-learn-integration-guide.md"; run add .; run commit -qm x
want "a key in that file" fail; has "a key in that file, by name and line" "docs/sk-learn-integration-guide.md:2  API-key(sk-)"

# a user's diff.interHunkContext does not merge hunks and shift the line numbers
fresh; seq 1 10 > "$W/h.js"; run add h.js; run commit -qm base
{ echo 1; echo two; seq 3 4; printf 'const t = "%s"\n' "$TOKEN"; seq 6 10; } > "$W/h.js"; run add h.js
git config --file "$T/gitconfig" diff.interHunkContext 5
run commit -qm x; git config --file "$T/gitconfig" --unset diff.interHunkContext
want "interHunkContext 5" fail; has "interHunkContext 5 keeps the line" "h.js:5  GitHub-token"
# a GIT_DIFF_OPTS=--unified=3 in the environment does not add context lines back and shift the line numbers
fresh; seq 1 10 > "$W/g.js"; run add g.js; run commit -qm base
{ seq 1 5; printf 'const t = "%s"\n' "$TOKEN"; seq 7 10; } > "$W/g.js"; run add g.js
GIT_DIFF_OPTS=--unified=3 run commit -qm x
want "GIT_DIFF_OPTS=--unified=3" fail; has "GIT_DIFF_OPTS=--unified=3 keeps the line" "g.js:6  GitHub-token"
# the repo's own pre-commit still sees the user's value, and sees it unset when it was
fresh; printf '#!/bin/sh\necho "${GIT_DIFF_OPTS-unset}" > "%s/own-diffopts"\n' "$T" > "$W/.git/hooks/pre-commit"; chmod +x "$W/.git/hooks/pre-commit"
echo a > "$W/a.js"; run add a.js; GIT_DIFF_OPTS=--unified=3 run commit -qm a
[ "$(cat "$T/own-diffopts" 2>/dev/null)" = --unified=3 ] && ok || bad "the repo's own pre-commit gets the user's GIT_DIFF_OPTS" "$(cat "$T/own-diffopts" 2>/dev/null)"
echo b > "$W/b.js"; run add b.js; run commit -qm b
[ "$(cat "$T/own-diffopts" 2>/dev/null)" = unset ] && ok || bad "the repo's own pre-commit gets GIT_DIFF_OPTS unset when it was" "$(cat "$T/own-diffopts" 2>/dev/null)"

# ── R28 to R32: the repo's own hooks ──
fresh
printf '#!/bin/sh\necho ran > "%s/own-pre-commit"\n' "$T" > "$W/.git/hooks/pre-commit"; chmod +x "$W/.git/hooks/pre-commit"
echo a > "$W/a.js"; run add a.js; run commit -qm a; want "R28 own pre-commit passes" pass
[ -f "$T/own-pre-commit" ] && ok || bad "R28 own pre-commit ran"
rm -f "$T/own-pre-commit"; echo 'A=1' > "$W/.env"; run add -f .env; run commit -qm e
want "R30 .env with own hook" fail
[ -f "$T/own-pre-commit" ] && bad "R30 own pre-commit ran after a finding" || ok
run rm -q --cached .env; rm -f "$W/.env"
printf '#!/bin/sh\nexit 1\n' > "$W/.git/hooks/pre-commit"
echo b > "$W/b.js"; run add b.js; run commit -qm b; want "R28 own pre-commit fails the commit" fail
rm "$W/.git/hooks/pre-commit"
printf '#!/bin/sh\ncp "$1" "%s/own-msg"\nexit 1\n' "$T" > "$W/.git/hooks/commit-msg"; chmod +x "$W/.git/hooks/commit-msg"
run commit -qm hello-msg; want "R31 own commit-msg fails the commit" fail
grep -q hello-msg "$T/own-msg" 2>/dev/null && ok || bad "R31 own commit-msg got the message file"
rm "$W/.git/hooks/commit-msg"
run commit -qm b; want "R32 no own hooks" pass
run checkout -q -b side; want "R32 post-checkout without own hook" pass
# linked worktree: the main repo's hooks folder is the one that runs
printf '#!/bin/sh\necho ran > "%s/own-wt"\n' "$T" > "$W/.git/hooks/pre-commit"; chmod +x "$W/.git/hooks/pre-commit"
git -C "$W" worktree add -q "$T/wt-$N" -b wt 2>/dev/null
echo w > "$T/wt-$N/w.js"; git -C "$T/wt-$N" add w.js; git -C "$T/wt-$N" commit -qm w 2>/dev/null
[ -f "$T/own-wt" ] && ok || bad "R28 own pre-commit runs in a linked worktree"
printf '%s\n' "$TOKEN" > "$T/wt-$N/s.js"; git -C "$T/wt-$N" add s.js
git -C "$T/wt-$N" commit -qm s 2>/dev/null && bad "a linked worktree commit is scanned" || ok

# ── R18 to R27: pushes ──
O="$T/origin.git"; git init -q --bare "$O"
fresh; P=$W; git -C "$P" remote add origin "$O"
run push -q origin main; want "R19 push main, no develop" pass
echo 2 >> "$P/README.md"; run commit -qam 2; run push -q origin main; want "R19 fast-forward main" pass
run commit -q --amend -m 2b; run push -q --force origin main; want "R20 rewrite main --force" fail
has "R27 names the remote ref" "refs/heads/main"; has "R27 gives the reason" "history this push does not contain"
LAST=$(printf '%s\n' "$ERR" | grep '^kitsune pre-push:' | tail -1)   # git adds its own error line after the hook's
case $LAST in *"--no-verify"*) ok ;; *) bad "R27 ends with the --no-verify line" "$ERR" ;; esac
run push -q --force-with-lease origin main; want "R20 rewrite main --force-with-lease" fail
run push -q origin :main; want "R21 delete main" fail; has "R21 names main" "refs/heads/main"
has "R21 gives the delete reason, not the rewrite one" "deleting main is refused"; lacks "R21 a delete is no rewrite" "history this push does not contain"
run reset -q --hard origin/main
run checkout -q -b feat/x; echo f > "$P/f.js"; run add f.js; run commit -qm f; run push -q origin feat/x
run commit -q --amend -m f2; run push -q --force origin feat/x; want "R22 rewrite feat/x" pass
run push -q origin :feat/x; want "R22 delete feat/x" pass
run checkout -q -b claude/thing-ab12cd; run push -q origin claude/thing-ab12cd
want "R23 generated name" fail; has "R23 says to rename" "git branch -m"
run push -q --no-verify origin claude/thing-ab12cd
run push -q origin :claude/thing-ab12cd; want "R24 delete generated" pass
run checkout -q -b claude/x-abcdeg; run push -q origin claude/x-abcdeg; want "R23 not hex" pass
run tag v1; run push -q origin v1; want "R26 tag" pass
# main got a commit from a second clone that this repo has not fetched
git clone -q "$O" "$T/other" 2>/dev/null; echo o >> "$T/other/README.md"
git -C "$T/other" commit -qam o 2>/dev/null; git -C "$T/other" push -q origin main 2>/dev/null
run checkout -q main; echo 3 >> "$P/README.md"; run commit -qam 3
run push -q origin main; want "unfetched remote commit" fail
run push -q --force origin main; want "unfetched remote commit, --force" fail
run fetch -q origin; run reset -q --hard origin/main
# develop: fast-forward passes, rewrite and delete fail
run checkout -q -b develop; run push -q origin develop; want "R25 create develop" pass
echo d > "$P/d.js"; run add d.js; run commit -qm d; run push -q origin develop; want "R25 fast-forward develop" pass
run commit -q --amend -m d2; run push -q --force origin develop; want "R20 rewrite develop" fail
run push -q origin :develop; want "R21 delete develop" fail; has "R21 delete develop reason" "deleting develop is refused"
# a repo with develop: main fails, also with several refs, and with develop only on a remote
run checkout -q main; echo 4 >> "$P/README.md"; run commit -qam 4
run push -q origin main; want "R18 main with local develop" fail; has "R18 names main" "refs/heads/main"
run checkout -q -b feat/y; run push -q origin feat/y main; want "R18 feat/y and main together" fail
has "R18 several refs names main" "refs/heads/main"
git -C "$O" rev-parse -q --verify refs/heads/feat/y >/dev/null && bad "R18 feat/y reached the remote" || ok
run push -q origin feat/y:master; want "R76 creating master on a remote without it, with develop" pass
echo 5 >> "$P/README.md"; run commit -qam 5
run push -q origin feat/y:master; want "R18 updating an existing master with develop" fail
run push -q origin :master; want "R21 delete master" fail; has "R21 delete master reason" "deleting master is refused"
run checkout -q main; run branch -D develop -q; run branch -D feat/y -q
git -C "$P" show-ref -q --verify refs/remotes/origin/develop && ok || bad "setup: origin/develop is known"
run push -q origin main; want "R18 develop only on a remote" fail
# the first push of main to an empty remote, in a repo with a local develop (R76)
fresh; git init -q --bare "$T/empty.git"; git -C "$W" remote add origin "$T/empty.git"; run branch develop
run push -q origin main; want "R76 first push of main, local develop" pass
# a generated name that holds a byte that is not valid UTF-8, under a UTF-8 locale (R75).
# The local file system cannot hold that ref, so HEAD is pushed to the name: the hook still sees it.
LC_ALL=en_US.UTF-8 run push origin "HEAD:refs/heads/claude/caf${LATIN}-ab12cd"
want "R75 generated name with a Latin-1 byte" fail; has "R75 generated name refused by the hook" "kitsune pre-push:"

# ── R29, R30: the repo's own pre-push ──
fresh; git init -q --bare "$T/own.git"; git -C "$W" remote add origin "$T/own.git"
printf '#!/bin/sh\ncat > "%s/own-push"\n' "$T" > "$W/.git/hooks/pre-push"; chmod +x "$W/.git/hooks/pre-push"
run push -q origin main; want "R29 push with own pre-push" pass
WANT_LINE="refs/heads/main $(git -C "$W" rev-parse HEAD) refs/heads/main $(git -C "$W" rev-parse HEAD | sed 's/./0/g')"
[ "$(cat "$T/own-push" 2>/dev/null)" = "$WANT_LINE" ] && ok || bad "R29 own pre-push got the ref line" "$(cat "$T/own-push" 2>/dev/null)"
rm -f "$T/own-push"; run push -q origin :main; want "R30 refused push" fail
[ -f "$T/own-push" ] && bad "R30 own pre-push ran after a refusal" || ok
# an inherited USER_LC_ALL does not reach the repo's own pre-push as the user's LC_ALL (R75)
printf '#!/bin/sh\ncat >/dev/null\necho "${LC_ALL-unset}" > "%s/own-push-locale"\n' "$T" > "$W/.git/hooks/pre-push"
run checkout -q -b feat/q; USER_LC_ALL=en_US.UTF-8 run push -q origin feat/q; want "R75 push with an inherited USER_LC_ALL" pass
[ "$(cat "$T/own-push-locale" 2>/dev/null)" = unset ] && ok || bad "R75 an inherited USER_LC_ALL does not reach the repo's own pre-push" "$(cat "$T/own-push-locale" 2>/dev/null)"
run checkout -q main
printf '#!/bin/sh\nexit 1\n' > "$W/.git/hooks/pre-push"
run checkout -q -b feat/z; run push -q origin feat/z; want "R29 own pre-push fails the push" fail

# the server-side hooks are forwarded too: the global hooksPath also covers a local bare repo
fresh; B="$T/hooked.git"; git init -q --bare "$B"; git -C "$W" remote add origin "$B"
printf '#!/bin/sh\necho ran > "%s/own-post-receive"\n' "$T" > "$B/hooks/post-receive"; chmod +x "$B/hooks/post-receive"
run push -q origin main; want "bare repo push" pass
[ -f "$T/own-post-receive" ] && ok || bad "the bare repo's own post-receive ran"
printf '#!/bin/sh\nexit 1\n' > "$B/hooks/pre-receive"; chmod +x "$B/hooks/pre-receive"
echo more >> "$W/README.md"; run commit -qam more; run push -q origin main; want "the bare repo's own pre-receive refuses" fail
# no push-to-checkout forwarder: git's own working tree update for updateInstead still runs
fresh; D=$W; git -C "$D" config receive.denyCurrentBranch updateInstead
git clone -q "$D" "$T/upd-src" 2>/dev/null; echo changed > "$T/upd-src/README.md"; git -C "$T/upd-src" commit -qam c
git -C "$T/upd-src" push -q origin main 2>"$T/err"; RC=$?; ERR=$(cat "$T/err")
want "push into an updateInstead repo" pass
[ "$(cat "$D/README.md")" = changed ] && ok || bad "updateInstead updates the working tree file" "$(cat "$D/README.md")"
[ -z "$(git -C "$D" status --porcelain)" ] && ok || bad "updateInstead leaves a clean status" "$(git -C "$D" status --porcelain)"

# ── R33 to R37: the installer step, always with a throwaway HOME and global config ──
# install <home> [args...]: runs the step, output in OUT, exit code in RC
install() {
  local h=$1; shift; mkdir -p "$h"
  OUT=$(HOME="$h" GIT_CONFIG_GLOBAL="$h/gitconfig" bash "$KITSUNE/bootstrap/install.sh" --only git-hooks "$@" 2>&1); RC=$?
}
hookspath() { GIT_CONFIG_GLOBAL="$1/gitconfig" git config --global --get core.hooksPath; }
same_folder() {  # same_folder <home>: every plugin hook file is installed, executable, byte for byte
  local f
  for f in "$HOOKS"/*; do
    cmp -s "$f" "$1/.claude/git-hooks/${f##*/}" && [ -x "$1/.claude/git-hooks/${f##*/}" ] || return 1
  done
}
H="$T/home"
install "$H"
[ "$RC" = 0 ] && ok || bad "R33 install exits 0" "$OUT"
same_folder "$H" && ok || bad "R33 files copied, executable" "$OUT"
# shellcheck disable=SC2088  # the literal tilde is the value the step writes
[ "$(hookspath "$H")" = '~/.claude/git-hooks' ] && ok || bad "R33 core.hooksPath set" "$(hookspath "$H")"
CFG=$(cat "$H/gitconfig")
install "$H"
case $OUT in *"nothing to do"*) ok ;; *) bad "R34 second run says nothing to do" "$OUT" ;; esac
case $OUT in *copy*|*" set "*) bad "R34 second run changes nothing" "$OUT" ;; *) ok ;; esac
[ "$(cat "$H/gitconfig")" = "$CFG" ] && ok || bad "R34 config unchanged"
echo '# edited' >> "$H/.claude/git-hooks/pre-commit"
install "$H"
same_folder "$H" && ok || bad "R37 a changed file is copied again" "$OUT"
# a copy with the plugin's bytes that is not executable is copied again, git skips such a hook
chmod -x "$H/.claude/git-hooks/pre-commit"
install "$H"
same_folder "$H" && ok || bad "a hook file without the executable bit is copied again" "$OUT"
case $OUT in *"copy pre-commit"*) ok ;; *) bad "the copy of the non-executable hook is named" "$OUT" ;; esac
# a file the plugin does not have is removed and named; a dry run names it and leaves it (R77)
printf '#!/bin/sh\nexit 1\n' > "$H/.claude/git-hooks/post-index-change"; chmod +x "$H/.claude/git-hooks/post-index-change"
install "$H" --dry-run
[ -e "$H/.claude/git-hooks/post-index-change" ] && ok || bad "R77 a dry run leaves an extra file" "$OUT"
case $OUT in *"would remove post-index-change"*) ok ;; *) bad "R77 a dry run names the extra file" "$OUT" ;; esac
install "$H"
[ ! -e "$H/.claude/git-hooks/post-index-change" ] && ok || bad "R77 an extra file is removed" "$OUT"
case $OUT in *"remove post-index-change"*) ok ;; *) bad "R77 the removed file is named" "$OUT" ;; esac
same_folder "$H" && [ "$RC" = 0 ] && ok || bad "R77 the plugin's files stay after the removal" "$OUT"
H2="$T/home2"; install "$H2" --dry-run
[ "$RC" = 0 ] && ok || bad "R35 dry run exits 0" "$OUT"
case $OUT in *would*) ok ;; *) bad "R35 dry run says what it would do" "$OUT" ;; esac
[ ! -e "$H2/.claude/git-hooks" ] && [ -z "$(hookspath "$H2")" ] && ok || bad "R35 dry run changes nothing"
H3="$T/home3"; mkdir -p "$H3"; GIT_CONFIG_GLOBAL="$H3/gitconfig" git config --global core.hooksPath /elsewhere
install "$H3"
[ "$RC" != 0 ] && ok || bad "R36 a foreign core.hooksPath fails the installer" "$OUT"
[ "$(hookspath "$H3")" = /elsewhere ] && ok || bad "R36 the foreign value is left"
case $OUT in *"do not run"*) ok ;; *) bad "R36 says kitsune's hooks do not run" "$OUT" ;; esac
H4="$T/home4"; mkdir -p "$H4"; GIT_CONFIG_GLOBAL="$H4/gitconfig" git config --global core.hooksPath "$H4/.claude/git-hooks"
install "$H4"
[ "$RC" = 0 ] && [ "$(hookspath "$H4")" = "$H4/.claude/git-hooks" ] && ok || bad "an absolute path to the folder is accepted" "$OUT"
# a trailing slash is the same folder, in both spellings
# shellcheck disable=SC2088  # the literal tilde is the value git expands
for v in '~/.claude/git-hooks/' "$H4/.claude/git-hooks/"; do
  GIT_CONFIG_GLOBAL="$H4/gitconfig" git config --global core.hooksPath "$v"
  install "$H4"
  [ "$RC" = 0 ] && [ "$(hookspath "$H4")" = "$v" ] && ok || bad "the value $v is accepted" "$OUT"
done
# a hooks folder that is a symlink is left alone: the step fails and changes nothing
H5="$T/home5"; mkdir -p "$H5/.claude" "$T/linked"; echo keep > "$T/linked/mine.txt"; ln -s "$T/linked" "$H5/.claude/git-hooks"
install "$H5"
[ "$RC" = 1 ] && ok || bad "a symlinked hooks folder fails the step" "$OUT"
[ "$(cat "$T/linked/mine.txt" 2>/dev/null)" = keep ] && ok || bad "the linked folder keeps its file" "$OUT"
[ ! -e "$T/linked/pre-commit" ] && [ -z "$(hookspath "$H5")" ] && ok || bad "a symlinked hooks folder gets no copy and no config" "$OUT"
case $OUT in *"$H5/.claude/git-hooks is a symlink"*) ok ;; *) bad "the message names the link" "$OUT" ;; esac
# an installed hook file that is a symlink is replaced, its target left as it was
H6="$T/home6"; mkdir -p "$H6/.claude/git-hooks"; echo outside > "$T/outside"; ln -s "$T/outside" "$H6/.claude/git-hooks/pre-commit"
install "$H6"
[ "$(cat "$T/outside")" = outside ] && ok || bad "the file a hook link points to is unchanged" "$OUT"
[ ! -L "$H6/.claude/git-hooks/pre-commit" ] && same_folder "$H6" && ok || bad "the link is replaced by the plugin's file" "$OUT"
# a link to a file with the plugin's bytes is replaced too
rm "$H6/.claude/git-hooks/commit-msg"; ln -s "$HOOKS/commit-msg" "$H6/.claude/git-hooks/commit-msg"
install "$H6"
[ ! -L "$H6/.claude/git-hooks/commit-msg" ] && same_folder "$H6" && ok || bad "a link with the plugin's bytes is replaced" "$OUT"
# a hook file that cannot be copied (a folder in its place): no global core.hooksPath, exit 1
H7="$T/home7"; mkdir -p "$H7/.claude/git-hooks/commit-msg/x"
install "$H7"
[ "$RC" = 1 ] && ok || bad "a failed copy fails the step" "$OUT"
[ -z "$(hookspath "$H7")" ] && ok || bad "a failed copy leaves core.hooksPath unset" "$OUT"
case $OUT in *"could not copy commit-msg"*) ok ;; *) bad "a failed copy names the file" "$OUT" ;; esac
case $OUT in *"global core.hooksPath was not set"*) ok ;; *) bad "a failed copy says an unset value was not set" "$OUT" ;; esac
case $OUT in *"s a directory"*) bad "a folder in a hook's place prints no raw tool error" "$OUT" ;; *) ok ;; esac
# with core.hooksPath already kitsune's, a failed copy leaves it and says so (R87)
# shellcheck disable=SC2088  # the literal tilde is the value the step writes
GIT_CONFIG_GLOBAL="$H7/gitconfig" git config --global core.hooksPath '~/.claude/git-hooks'
install "$H7"
# shellcheck disable=SC2088  # the literal tilde is the value the step writes
[ "$RC" = 1 ] && [ "$(hookspath "$H7")" = '~/.claude/git-hooks' ] && ok || bad "a failed copy leaves a set core.hooksPath" "$OUT"
case $OUT in *"was left as it was (~/.claude/git-hooks)"*) ok ;; *) bad "a failed copy says a set value was left as it was" "$OUT" ;; esac
case $OUT in *"was not set"*) bad "a failed copy does not say a set value was not set" "$OUT" ;; *) ok ;; esac
# a foreign core.hooksPath and a failed copy: the value is left and the step says kitsune's hooks do not run (R36, R87)
H10="$T/home10"; mkdir -p "$H10/.claude/git-hooks/commit-msg/x"; GIT_CONFIG_GLOBAL="$H10/gitconfig" git config --global core.hooksPath /elsewhere
install "$H10"
[ "$RC" = 1 ] && [ "$(hookspath "$H10")" = /elsewhere ] && ok || bad "a failed copy with a foreign value exits 1 and leaves it" "$OUT"
case $OUT in *"could not copy commit-msg"*"/elsewhere"*"do not run"*) ok ;; *) bad "a failed copy with a foreign value names the file and the value and says the hooks do not run" "$OUT" ;; esac
case $OUT in *"s a directory"*) bad "a folder in a hook's place prints no raw tool error, foreign value" "$OUT" ;; *) ok ;; esac
# a copy that fails keeps the old hook file, leaves no temp file and exits 1
H11="$T/home11"; install "$H11"; echo '# edited' >> "$H11/.claude/git-hooks/pre-commit"; BEFORE=$(cat "$H11/.claude/git-hooks/pre-commit")
mkdir -p "$T/stubcp"; printf '#!/bin/sh\nexit 1\n' > "$T/stubcp/cp"; chmod +x "$T/stubcp/cp"
PATH="$T/stubcp:$OLD_PATH"; install "$H11"; PATH=$OLD_PATH
[ "$RC" = 1 ] && ok || bad "a failing cp fails the step" "$OUT"
[ "$(cat "$H11/.claude/git-hooks/pre-commit" 2>/dev/null)" = "$BEFORE" ] && ok || bad "a failing cp leaves the old pre-commit" "$OUT"
[ -z "$(find "$H11/.claude/git-hooks" -name '.*' -type f)" ] && ok || bad "a failing cp leaves no temp file" "$(ls -A "$H11/.claude/git-hooks")"
case $OUT in *"could not copy pre-commit"*) ok ;; *) bad "a failing cp names the file" "$OUT" ;; esac
# a dry run with a folder in a hook's place says what the real run does: no "would set" (R35, R87)
H12="$T/home12"; mkdir -p "$H12/.claude/git-hooks/commit-msg/x"
install "$H12" --dry-run
case $OUT in *"would set"*) bad "R35 a dry run with a folder in a hook's place does not say it would set core.hooksPath" "$OUT" ;; *) ok ;; esac
case $OUT in *"could not copy commit-msg"*) ok ;; *) bad "R35 a dry run names the failed copy" "$OUT" ;; esac
[ "$RC" = 1 ] && [ -z "$(hookspath "$H12")" ] && ok || bad "R35 a dry run with a folder in a hook's place exits 1 and sets nothing" "$OUT"
# a link to a folder in a hook's place is replaced by the plugin's file, the folder keeps its content (R82)
H13="$T/home13"; mkdir -p "$H13/.claude/git-hooks" "$T/linkdir"; echo keep > "$T/linkdir/k"; ln -s "$T/linkdir" "$H13/.claude/git-hooks/commit-msg"
install "$H13"
[ ! -L "$H13/.claude/git-hooks/commit-msg" ] && [ -f "$H13/.claude/git-hooks/commit-msg" ] && cmp -s "$HOOKS/commit-msg" "$H13/.claude/git-hooks/commit-msg" && ok || bad "a link to a folder in a hook's place is replaced by the plugin's file" "$OUT"
[ "$(cat "$T/linkdir/k" 2>/dev/null)" = keep ] && [ "$(ls -A "$T/linkdir")" = k ] && ok || bad "the folder a hook link pointed to keeps its content" "$(ls -A "$T/linkdir")"
[ "$RC" = 0 ] && same_folder "$H13" && ok || bad "a link to a folder is replaced and the step passes" "$OUT"
# an extra file that cannot be removed (a read-only hooks folder): the step fails, names the file, and
# rm's own stderr is not printed (skipped as root, where the folder stays writable)
if [ "$(id -u)" != 0 ]; then
  H14="$T/home14"; install "$H14"; echo x > "$H14/.claude/git-hooks/extra-hook"; chmod 555 "$H14/.claude/git-hooks"
  install "$H14"; chmod 755 "$H14/.claude/git-hooks"
  [ "$RC" = 1 ] && ok || bad "an extra file that cannot be removed fails the step" "$OUT"
  case $OUT in *"FAILED to remove extra-hook"*) ok ;; *) bad "the failed removal names the file" "$OUT" ;; esac
  printf '%s\n' "$OUT" | grep -q '^rm:' && bad "no output line starts with rm:" "$OUT" || ok
fi

# the installed copy works: a .env commit fails under it
W="$T/installed"; HOME="$H" GIT_CONFIG_GLOBAL="$H/gitconfig" git init -q "$W"; echo 'A=1' > "$W/.env"
HOME="$H" GIT_CONFIG_GLOBAL="$H/gitconfig" git -C "$W" add -f .env
HOME="$H" GIT_CONFIG_GLOBAL="$H/gitconfig" git -C "$W" commit -qm e 2>"$T/err" >/dev/null; RC=$?; ERR=$(cat "$T/err")
want "installed hooks fail a .env commit" fail; has "installed hooks name the file" ".env"

# _forward missing from the installed folder: the kitsune checks still decide and say the repo's
# own hook was not run. The forwarders stay byte-simple, so a forwarded name that runs on a
# commit (prepare-commit-msg) still fails it with git's own message (ruling).
H8="$T/home8"; install "$H8"; rm "$H8/.claude/git-hooks/_forward"
in_h8() { HOME="$H8" GIT_CONFIG_GLOBAL="$H8/gitconfig" "$@"; }
W="$T/noforward"; in_h8 git init -q "$W"; echo a > "$W/a.txt"; in_h8 git -C "$W" add a.txt
in_h8 git -C "$W" hook run pre-commit 2>"$T/err"; RC=$?; ERR=$(cat "$T/err")
want "_forward missing: a clean pre-commit passes" pass
has "_forward missing: pre-commit says so" "the repo's own pre-commit was not run: _forward is missing"
in_h8 git -C "$W" commit -qm a 2>"$T/err"; RC=$?; ERR=$(cat "$T/err")
want "_forward missing: prepare-commit-msg still fails the commit (ruling)" fail
has "_forward missing: the commit names _forward first" "kitsune pre-commit: the repo's own pre-commit was not run"
printf 'k = %s\n' "$AWSKEY" > "$W/k.txt"; in_h8 git -C "$W" add k.txt
in_h8 git -C "$W" hook run pre-commit 2>"$T/err"; RC=$?; ERR=$(cat "$T/err")
want "_forward missing: a key is still refused" fail; has "_forward missing: the key is named" "k.txt:1  AWS-key"
lacks "_forward missing: a refusal does not reach the _forward line" "_forward is missing"
# a remote with its own hooks folder, so only the local pre-push runs from the install
OB="$T/noforward.git"; git init -q --bare "$OB"; git -C "$OB" config core.hooksPath hooks
in_h8 git -C "$W" remote add origin "$OB"; in_h8 git -C "$W" reset -q k.txt
# the setup commit runs without hooks: --no-verify does not skip prepare-commit-msg
printf 'b\n' > "$W/b.txt"; in_h8 git -C "$W" add b.txt; in_h8 git -C "$W" -c core.hooksPath=/dev/null commit -qm b
in_h8 git -C "$W" push -q origin HEAD:refs/heads/feat/x 2>"$T/err"; RC=$?; ERR=$(cat "$T/err")
want "_forward missing: a push to a feature branch passes" pass
has "_forward missing: pre-push says so" "the repo's own pre-push was not run: _forward is missing"

echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
