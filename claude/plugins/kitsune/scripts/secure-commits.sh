#!/bin/bash
# Scans staged content for secrets before `git commit` (PreToolUse Bash).

source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
source "$(dirname "$0")/_parse-input.sh"
source "$(dirname "$0")/_git-cmd.sh"
[ -z "$HOOK_COMMAND" ] && exit 0

# Only trigger on git commit: every `git … commit` in the command, scanned in the
# repo it targets (git -C <repo>, cd <repo> &&).
gc_parse "$HOOK_COMMAND" "$HOOK_CWD"
COMMITS=$(gc_find commit)
[ -z "$COMMITS" ] && exit 0

emit() {
  local decision="$1" reason="$2"
  reason=${reason//\\/\\\\}
  reason=${reason//\"/\\\"}
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"%s","permissionDecisionReason":"%s"}}\n' "$decision" "$reason"
  # exit 0 so Claude Code honors the JSON ask/deny. exit 2 would DISCARD the JSON
  # and read empty stderr instead — swallowing the reason and turning every ask
  # into a silent hard block. (Same fix already applied in security-gate.sh.)
  exit 0
}
deny() { emit deny "DANGER - SecureCommits: $1"; }
# An ask waits until every commit is scanned, so a deny for a later one still wins.
ASK=""
ask()  { [ -n "$ASK" ] || ASK="$1"; }

# The diff the pending paths bring (worktree against the index), new files in full:
# they are marked intent-to-add in a scratch copy of the index, never the real one.
pending_diff() {
  local idx
  idx=$(mktemp "${TMPDIR:-/tmp}/ranger-index.XXXXXX") || return 0
  cp "$(gc_git "$1" rev-parse --absolute-git-dir 2>/dev/null)/index" "$idx" 2>/dev/null || rm -f "$idx"
  gc_opts "$1"
  top0() { printf '%s\n' "$1" | sed 's/^/:(top,literal)/' | tr '\n' '\0'; }  # root-relative pathspecs
  top0 "$2" | GIT_INDEX_FILE="$idx" xargs -0 git "${GC_OPTS[@]}" add -N -f -- >/dev/null 2>&1
  top0 "$2" | GIT_INDEX_FILE="$idx" xargs -0 git "${GC_OPTS[@]}" diff -- 2>/dev/null
  rm -f "$idx"
}

scan() {
  local i="$1" STAGED PENDING BAD_ENV BAD_KEYS LIST ADDED REVIEW M=""
  # what the commit takes: the index plus what an earlier `git add` / -a adds to it
  PENDING=$(gc_pending "$i" added)
  STAGED=$( { gc_git "$i" diff --cached --name-only 2>/dev/null; printf '%s\n' "$PENDING"; } | sed '/^$/d')
  [ -z "$STAGED" ] && return

  # ── .env files (allow .example/.sample/.template/.dist variants) ──
  BAD_ENV=$(echo "$STAGED" | grep -E '(^|/)\.env($|\.[^/]+$)' | grep -vE '\.(example|sample|template|dist)(\.|$)' || true)
  if [ -n "$BAD_ENV" ]; then
    LIST=$(echo "$BAD_ENV" | tr '\n' ',' | sed 's/,$//')
    deny ".env file(s) staged: $LIST. Use .env.example instead."
  fi

  # ── key/credential files ──
  BAD_KEYS=$(echo "$STAGED" | grep -iE '\.(pem|pfx|p12|keystore|jks)$|(^|/)id_rsa$|(^|/)id_ed25519$' || true)
  if [ -n "$BAD_KEYS" ]; then
    LIST=$(echo "$BAD_KEYS" | tr '\n' ',' | sed 's/,$//')
    deny "credential file(s) staged: $LIST."
  fi

  # ── scan staged diff (added lines only) ──
  ADDED=$( { gc_git "$i" diff --cached 2>/dev/null; [ -z "$PENDING" ] || pending_diff "$i" "$PENDING"; } \
    | grep -E '^\+[^+]' || true)
  [ -z "$ADDED" ] && return

  echo "$ADDED" | grep -qE 'AKIA[0-9A-Z]{16}' && M="$M AWS-key;"
  echo "$ADDED" | grep -qiE '(aws_secret_access_key|aws_secret)[[:space:]]*[=:][[:space:]]*["\x27]?[A-Za-z0-9/+=]{40}' && M="$M AWS-secret;"
  echo "$ADDED" | grep -qE '(ghp_|gho_|ghs_|ghr_|github_pat_)[a-zA-Z0-9_]{20,}' && M="$M GitHub-token;"
  echo "$ADDED" | grep -qE 'sk-(ant-|proj-)?[a-zA-Z0-9_-]{20,}' && M="$M API-key(sk-);"
  echo "$ADDED" | grep -qE '(sk|rk|pk)_(live|test)_[a-zA-Z0-9]{20,}' && M="$M Stripe-key;"
  echo "$ADDED" | grep -qE 'xox[bpras]-[0-9a-zA-Z-]{10,}' && M="$M Slack-token;"
  echo "$ADDED" | grep -qE -- '-----BEGIN[[:space:]]+(RSA |EC |DSA |OPENSSH )?PRIVATE KEY-----' && M="$M private-key;"
  echo "$ADDED" | grep -qE '(mongodb|postgres|postgresql|mysql|redis|amqp)(\+[a-z]+)?://[^:[:space:]/@]+:[^@[:space:]]+@[^[:space:]/]+' && M="$M conn-string-with-creds;"

  if echo "$ADDED" | grep -qiE '(password|secret|api[_-]?key|api[_-]?token)[[:space:]]*[=:][[:space:]]*["\x27][^"\x27$\{]{12,}["\x27]'; then
    if ! echo "$ADDED" | grep -qiE 'process\.env|os\.environ|getenv|\$\{|env\(|ENV\[|import\.meta\.env'; then
      M="$M hardcoded-credential-literal;"
    fi
  fi

  REVIEW="$(gc_show "$i") diff --cached"
  [ -n "$PENDING" ] && REVIEW="$(gc_show "$i") diff HEAD, and read the new files the earlier git add stages,"
  [ -n "$M" ] && ask "possible secret(s) in the diff this commit takes:$M Run $REVIEW to review."
}

for i in $COMMITS; do scan "$i"; done
[ -n "$ASK" ] && emit ask "SecureCommits: $ASK"
exit 0
