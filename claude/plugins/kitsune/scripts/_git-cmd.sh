#!/bin/bash
# Shared helper for the git gates: find every git invocation in a Bash command
# string, with its subcommand, its arguments and the repo it acts on.
#
#   source "$(dirname "$0")/_git-cmd.sh"
#   gc_parse "$COMMAND" "$SESSION_CWD"         # fills GC_N and the GC_* arrays
#   for i in $(gc_find commit); do             # every `git … commit` in the command
#     gc_git "$i" diff --cached --name-only    # git, pointed at that invocation's repo
#     gc_flag "$i" a --all && …                # -a, a cluster like -am, or --all (gc_flag_all: past --)
#     gc_known "$i" || …                       # its repo is a guess (a variable path)
#     gc_via "$i" || gc_env "$i" || …          # behind an unread command, or a changed environment
#     gc_pending "$i"                          # paths an earlier `git add` / -a adds
#   done
#
# Understood: quoting ('…', "…", $'…', \), comments, ; && || | & and newlines,
# ( ) subshells, $( ) ` ` <( ) substitutions (parsed as commands of their own),
# heredoc and here-string bodies (data, unless a shell reads its script from them:
# `bash <<'EOF'`, `bash -s`), redirections, $'…' escapes, the wrappers command (-p -v -V),
# builtin, exec (-a NAME, -l, -c as env -i), nohup, time (-p) and coproc (also named),
# env with -i, -u, -v, -0, --debug, --null and NAME=value, timeout/gtimeout and nice
# with their options (each also named by a path), `function name { … }`,
# `bash|sh|zsh -c '…'` (after options with values: -o NAME, -euo NAME, --rcfile FILE) and
# `eval …` (parsed again), cd/pushd (followed through the command, undone when a
# subshell closes), and git's global options before the subcommand: -C (cumulative, as in
# git), -c, --git-dir, --work-tree, --namespace, --config-env, --attr-source and every
# flag (-p, -P, --no-pager, --bare, …). git, the shells and env match in any letter case,
# with .exe, with zsh's leading = and as a glob pattern (gi[t], /usr/bin/gi?): _gc_is.
# A word that holds a group (git(N), (gi|xx)t, @(git)) is read as git. An unquoted word with
# a brace list is expanded ({git,push}, x{a..c}, an empty result dropped), $'…' decodes \u,
# \U and \c too, and $"…" is read as "…".
# Any other command word is unread (GC_VIA): its options are not known, so every later
# word `git` whose next words hold a subcommand starts a call (with every word after it)
# and a shell word is read as a shell. echo, printf and the headers of for, select and case
# are data. A wrapper outside its grammar is unread. Past 8 levels of nesting nothing is
# read (GC_DEEP).
# Environment changes (GC_ENV): NAME=value prefixes and env for their own call, and at the
# level of a scope export/declare -x/typeset -x, an assignment, unset or name word
# (read HOME, printf -v HOME, for HOME in, r=HOME) for HOME, PATH, XDG_CONFIG_HOME and
# GIT_*, an assignment inside $(( )), $[ ] or ${ } (${HOME::=x}: _gc_xscan), allexport (set -a,
# setopt allexport, set -k, an option word built by a substitution: every commit and push in
# the scope), and a NAME=value argument under `set -k`. A change
# at the level of a scope counts for every call in it, before or after it in the text.
# A $( ) is a scope of its own, eval shares its caller's, a ( ) does not end one.
# Names on _GC_ENV_PASS are left out.
# Quoted text is data: `echo "git commit"` is not a git invocation, and behind an unread
# command `ssh host 'git push'` stays data. Only an unread env reads the string of -S
# (--split-string) as words of its command.
# Not understood: git or shell aliases, a function called by its name, a file read with
# source, the value of an environment variable (GIT_DIR=/x is a change, /x is not
# followed), and variables other than $HOME: a `-C "$X"`, `cd "$X"` or `cd -` keeps the previous
# directory (the session's repo, for callers that need one) and marks the
# invocation's repo unknown (GC_KNOWN=0), so a gate can ask instead of judging the
# wrong repo. An absolute path later in the command makes it known again.
#
# bash 3.2 (macOS /bin/bash): no namerefs, no associative arrays. The parser's
# helpers share state through bash's dynamic scoping (the callers' locals). It runs
# in the C locale, reads plain runs in 512-byte windows and leaves heredoc bodies to
# one grep each, so a long heredoc (a file write) stays linear. Each token still
# costs O(length) in bash, so the work is charged to one budget (_GC_BUDGET_MAX): a command
# that spends it is not read further and GC_DEEP is set.

_GC_US=$'\x1f'                               # terminates each stored argument
_GC_SPECIAL=$' \t\n\'"\\\\$`;&|()<>'         # ends a run of plain word text
_GC_DQ=$'"\\\\$`'                            # ends a run of text inside "…"
# bash 3.2 reads a regex with ( ) or | reliably only from a variable
_GC_ASSIGN='^([A-Za-z_][A-Za-z0-9_]*)[+]?='   # NAME=value, NAME+=value
_GC_DURATION='^[0-9]+(\.[0-9]+)?[smhd]?$'    # timeout's duration
_GC_NICENESS='^(-n|--adjustment=|-)-?[0-9]+$' # nice -n10, --adjustment=5, -10
# a {, later a , or ., later a }: a regex is linear in the word, the glob 1*{*[,.]*}* took over 10 s for 10 KB
_GC_BRACE_RE='[{].*[,.].*[}]'

# _gc_tr <mode> <text>: _R = the text with q: quotes, backslashes and $ taken out, u: _ and -
# taken out, n: every character outside A-Za-z0-9._+- as ? (R38), b: every backslash pair
# as a space, f: ${ as $ and every other character outside A-Za-z0-9_./$ as a space.
# bash 3.2 takes time that grows with the cube of the distance to the first match for
# ${x//[…]/…} (27 seconds for 20 KB) and copies the whole string for ${x:k:n}, so the text
# is read in chunks of 4096 and each chunk in windows of 128 characters.
_gc_tr() {
  local k=0 j c w skip=0 dol=0
  _R=''
  while [ "$k" -lt "${#2}" ]; do
    c=${2:k:4096}; k=$((k + 4096)); j=0
    while [ "$j" -lt "${#c}" ]; do
      w=${c:j:128}; j=$((j + 128))
      if [ "$skip" = 1 ]; then w=${w:1}; skip=0; fi          # b: the pair began in the window before
      if [ "$dol" = 1 ]; then [ "${w:0:1}" = '{' ] && w=${w:1}; dol=0; fi   # f: ${ across the edge
      case $1 in
        q) w=${w//[\"\'\\\$]/} ;;
        u) w=${w//[_-]/} ;;
        n) w=${w//[^A-Za-z0-9._+-]/?} ;;
        b) w=${w//\\?/ }; case $w in *\\) w=${w%\\}' '; skip=1 ;; esac ;;
        f) w=${w//\$\{/\$}; case $w in *\$) dol=1 ;; esac; w=${w//[^A-Za-z0-9_.\/\$]/ } ;;
      esac
      _R+=$w
    done
  done
}

# Finish the current word of _gc_tok: a redirection target is dropped, a heredoc
# delimiter is queued, anything else becomes a W token.
_gc_end() {
  [ "$inw" = 1 ] || return 0
  case $pend in
    r) ;;
    h|H) hd+=("$pend$w") ;;
    b) [ "$emit" = 1 ] && _T+=("H$w") ;;        # here-string: a body, like a heredoc
    *)
      if [ "$emit" = 1 ]; then
        if [ "$br" = 1 ] && [[ $w =~ $_GC_BRACE_RE ]]; then _gc_brace "$w"; else _T+=("W$w"); fi
      fi ;;
  esac
  w=''; inw=0; pend=''; br=0
}

# _gc_brace <word>: the word's brace expansion as W tokens, as bash and zsh expand an
# unquoted word: pre{a,b}post is preapost prebpost, groups nest and repeat, {a..e} is a
# letter sequence. ${…} is a variable, a {…} without a top-level comma stays as it is, and
# a number sequence stays as it is (digits never spell git or an option). An empty result is
# dropped, as bash drops it. Past 256 steps (words taken from the stack, unfinished ones
# included) it stops: the words finished so far stay (255 for one flat list), the word itself
# is added as it stands, and GC_DEEP gets bit 4 when it may spell git, a shell or env (_gc_spells).
# The rest of the command is still read, so bit 4 is not bit 2 (part of the command not read).
_gc_brace() {
  local w i j d p c pre post lo hi k n=0
  local -a q=("$1") alt
  while [ ${#q[@]} -gt 0 ]; do
    w=${q[${#q[@]}-1]}; unset "q[${#q[@]}-1]"   # a stack: its top is the next word in order
    n=$((n + 1))
    if [ "$n" -gt 256 ]; then _gc_spells "$1" && GC_DEEP=$((GC_DEEP | 4)); _T+=("W$1"); return 0; fi
    i=0; alt=()
    while :; do                              # the first { with a top-level , or a .. sequence
      p=${w:i}
      case $p in *'{'*) ;; *) break ;; esac
      p=${p%%'{'*}; i=$((i + ${#p}))
      if [ "$i" -gt 0 ] && [ "${w:i-1:1}" = '$' ]; then i=$((i + 1)); continue; fi
      d=0; j=$((i + 1)); k=$j
      while [ "$j" -lt "${#w}" ]; do
        _GC_BUDGET=$((_GC_BUDGET - 1 - ${#w} / 1024))   # ${w:j:1} copies the word
        if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); _T+=("W$1"); return 0; fi
        c=${w:j:1}
        case $c in
          '{') d=$((d + 1)) ;;
          '}') [ "$d" = 0 ] && break; d=$((d - 1)) ;;
          ,) if [ "$d" = 0 ]; then alt+=("${w:k:j-k}"); k=$((j + 1)); fi ;;
        esac
        j=$((j + 1))
      done
      if [ "$j" -lt "${#w}" ]; then
        if [ ${#alt[@]} -gt 0 ]; then alt+=("${w:k:j-k}"); break; fi
        p=${w:i+1:j-i-1}
        if [[ $p =~ ^[A-Za-z]\.\.[A-Za-z]$ ]]; then
          printf -v lo '%d' "'${p:0:1}"; printf -v hi '%d' "'${p:3:1}"
          while :; do
            printf -v c '%o' "$lo"; printf -v c "\\$c"; alt+=("$c")
            [ "$lo" = "$hi" ] && break
            if [ "$lo" -lt "$hi" ]; then lo=$((lo + 1)); else lo=$((lo - 1)); fi
          done
          break
        fi
      fi
      alt=(); i=$((i + 1))
    done
    if [ ${#alt[@]} -eq 0 ]; then
      [ -n "$w" ] && _T+=("W$w")             # bash drops an empty result: {git,} push is git push
      continue
    fi
    pre=${w:0:i}; post=${w:j+1}
    for ((k = ${#alt[@]} - 1; k >= 0; k--)); do q+=("$pre${alt[k]}$post"); done
  done
}

# _gc_ansi <text of $'…'>: _R = the text with the escapes printf %b does not decode in the C
# locale turned into ones it does: \uHHHH and \UHHHHHHHH below 0x80 into \xHH, any other code
# point and \cX into the control character \x01 (neither spells a letter of git), and \', \"
# and \? into the plain character, which printf %b keeps with its backslash.
_gc_ansi() {
  local r=$1 o='' h
  while :; do
    _GC_BUDGET=$((_GC_BUDGET - 1 - ${#r} / 256))   # each step copies the rest
    if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); break; fi
    case $r in *\\*) ;; *) break ;; esac
    o+=${r%%\\*}; r=\\${r#*\\}
    case ${r:1:1} in
      u|U)
        if [ "${r:1:1}" = u ]; then h=${r:2:4}; else h=${r:2:8}; fi
        h=${h%%[!0-9A-Fa-f]*}
        if [ -z "$h" ]; then o+='\\'${r:1:1}; r=${r:2}; continue; fi
        r=${r:2+${#h}}
        if [ $((16#$h)) -lt 128 ]; then printf -v h '\\x%02x' $((16#$h)); o+=$h; else o+='\x01'; fi ;;
      c) o+='\x01'; r=${r:3} ;;
      [\'\"?]) o+=${r:1:1}; r=${r:2} ;;
      *) o+=${r:0:2}; r=${r:2} ;;
    esac
  done
  _R=$o$r
}
# An operator ends the open command: lo (the start of the open command, for the cut at the
# reserve) moves only at the level that emits, so a scan inside $( … ) keeps the outer start.
_gc_op() { _gc_end; pend=''; [ "$emit" = 1 ] && { _T+=("O$1"); lo=$i; }; }

# _gc_upto <pos> <chars>: _R = s from <pos> up to the first of <chars> (a bracket
# expression body), or to the end. Reads 512-char windows instead of the whole rest.
_gc_upto() {
  local k=$1 win cut
  _R=''
  while :; do
    win=${s:k:512}; cut=${win%%[$2]*}
    _R+=$cut
    [ "${#cut}" -lt 512 ] && return 0
    k=$((k + 512))
  done
}

# At s[i] = $( <( or >(: scan to the closing ) and keep the inside as an S token. $(( … )) is
# also arithmetic, read in the current scope: its text is an X token too.
# Each level is a call of _gc_tok, and bash's stack ends past about 2,000 of them, so past 64
# levels (_GC_NEST) the rest is not read: GC_DEEP gets the depth bit when it holds the text git.
_GC_NEST=0
_gc_capture() {
  if [ "$_GC_NEST" -ge 64 ]; then
    _gc_has_git "${s:i}" && GC_DEEP=$((GC_DEEP | 1))
    _P=$((n + 1))
  else
    _GC_NEST=$((_GC_NEST + 1)); _gc_tok "$s" $((i + 2)) 0 "$lo"; _GC_NEST=$((_GC_NEST - 1))
  fi
  if [ "$emit" = 1 ]; then
    _T+=("S${s:i+2:_P-i-3}")
    [ "${s:i:3}" = '$((' ] && _T+=("Xa${s:i+2:_P-i-3}")
  fi
  w+='$()'; inw=1; i=$_P
}

# _gc_close <pos> <open> <close>: _P = the position after the <close> that matches an <open>
# before <pos>, or one past the end when none does (as if a <close> followed the string, so
# the caller's length _P-pos-1 is never negative). Jumps from bracket to bracket in
# 512-character windows.
_gc_close() {
  local k=$1 d=1
  while [ "$k" -lt "$n" ]; do
    _GC_BUDGET=$((_GC_BUDGET - u))
    if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); break; fi
    _gc_upto "$k" "$3$2"
    k=$((k + ${#_R}))
    case ${s:k:1} in
      "$2") d=$((d + 1)) ;;
      "$3") d=$((d - 1)); [ "$d" = 0 ] && { _P=$((k + 1)); return 0; } ;;
    esac
    k=$((k + 1))
  done
  _P=$((n + 1))
}

# At s[i] = $ or `: take a $( … ) or ` … ` as an S token, or a plain $. The text of a $[ … ]
# (arithmetic) or a ${ … } (a parameter) is also kept as an X token for _gc_xscan.
_gc_sub() {
  local j c2
  if [ "${s:i:2}" = '$(' ]; then
    _gc_capture
  elif [ "${s:i:1}" = '`' ]; then
    j=$((i + 1))
    while [ "$j" -lt "$n" ]; do
      # from one ` or \ to the next in 512-character windows, a step each, as the tokenizer's loop
      # charges its steps. At the reserve that loop stops and reads the rest
      _GC_BUDGET=$((_GC_BUDGET - u))
      if [ "$_GC_BUDGET" -le "$_GC_RESERVE" ]; then i=$j; return 0; fi
      _gc_upto "$j" '\\`'; j=$((j + ${#_R}))
      [ "$j" -lt "$n" ] || break
      c2=${s:j:1}
      [ "$c2" = '`' ] && break
      [ "$c2" = '\' ] && j=$((j + 1))
      j=$((j + 1))
    done
    [ "$j" -lt "$n" ] || j=$n
    [ "$emit" = 1 ] && _T+=("S${s:i+1:j-i-1}")
    w+='$()'; inw=1; i=$((j + 1))
  else
    # an unclosed bracket copies the rest of the string. Its callers, the tokenizer's loop and the
    # double quote loop, stop at the reserve, so that happens once at most after it is reached
    if [ "$emit" = 1 ]; then
      case ${s:i+1:1} in
        '[') _gc_close $((i + 2)) '[' ']'; _T+=("Xa${s:i+2:_P-i-3}") ;;
        '{') _gc_close $((i + 2)) '{' '}'; _T+=("Xp${s:i+2:_P-i-3}") ;;
      esac
    fi
    w+='$'; inw=1; i=$((i + 1))
  fi
}

# _gc_tok <string> <pos> <emit>: tokenize from <pos>. With emit=1, append to the
# caller's _T: "W<word>" (quotes removed), "O<operator>", "S<substitution>",
# "H<heredoc or here-string body>", "Xa<text of $(( )) or $[ ]>", "Xp<text of ${ }>".
# With emit=0 it only scans a $( … ): it stops after the `)` that closes it and
# leaves that position in _P. <lo>: the start of the open command around that $( … ).
# bash 3.2 copies the string for each ${s:i:1}, so a step costs the length: each step costs
# 1 + length/8192 from the work budget and each heredoc (a grep) 200. When only the reserve
# is left, the rest is not read, and GC_DEEP is set when the open command, from its start
# to the end of the string, can hold a git call: its words read so far are no full call.
_gc_tok() {
  local s=$1 i=$2 emit=$3 n=${#1} c rest pre j d g t blen w='' inw=0 pend='' depth=0 br=0 _R lo=${4:-$2}
  local u=$((1 + ${#1} / 8192))
  local -a hd=()
  while [ "$i" -lt "$n" ]; do
    _GC_BUDGET=$((_GC_BUDGET - u))
    # it stops at the reserve, which pays for parsing the words read so far. The rest, with
    # the command it cuts (git push read, --force not), is not read: a spent budget counts
    # only when that text can hold a git call
    if [ "$_GC_BUDGET" -le "$_GC_RESERVE" ]; then
      _gc_has_git "${s:lo}" && GC_DEEP=$((GC_DEEP | 2)); break
    fi
    c=${s:i:1}
    case $c in
      ' '|$'\t') _gc_end; i=$((i + 1)) ;;
      $'\n')
        _gc_end; i=$((i + 1))
        for d in "${hd[@]}"; do                # the heredoc bodies start here
          [ "$_GC_BUDGET" -le "$_GC_RESERVE" ] && break   # the loop above stops and reads the rest
          _GC_BUDGET=$((_GC_BUDGET - 200))
          t=${d:0:1}; d=${d:1}; j=$i; blen=$((n - i))
          # grep finds the delimiter line (byte offset:line) in one linear pass;
          # <<- allows tabs before it
          if [ "$t" = h ]; then
            pre=$(printf '%s\n' "${s:i}" | LC_ALL=C grep -bxFm1 -- "$d")
          else
            pre=$(printf '%s\n' "${s:i}" | LC_ALL=C grep -bxEm1 -- \
              "$(printf '\t')*$(printf '%s' "$d" | sed 's/[][\.*^$+?(){}|/]/\\&/g')")
          fi
          if [ -n "$pre" ]; then blen=${pre%%:*}; rest=${pre#*:}; i=$((i + blen + ${#rest} + 1)); else i=$n; fi
          [ "$emit" = 1 ] && _T+=("H${s:j:blen}")
        done
        hd=(); _gc_op ';' ;;
      '#')
        if [ "$inw" = 1 ]; then w+=$c; i=$((i + 1))
        else _gc_upto "$i" $'\n'; i=$((i + ${#_R})); fi ;;
      "'")
        _gc_upto $((i + 1)) "'"
        w+=$_R; inw=1; i=$((i + ${#_R} + 2)) ;;
      '"')
        inw=1; i=$((i + 1))
        while [ "$i" -lt "$n" ]; do
          # each step copies the string, charged at half the weight of a step of the loop above
          # (24 KB of escaped quotes stay read whole). At the reserve that loop stops and reads the rest
          _GC_BUDGET=$((_GC_BUDGET - 1 - n / 16384))
          [ "$_GC_BUDGET" -le "$_GC_RESERVE" ] && break
          _gc_upto "$i" "$_GC_DQ"
          w+=$_R; i=$((i + ${#_R}))
          c=${s:i:1}
          case $c in
            '"') i=$((i + 1)); break ;;
            '\')
              case ${s:i+1:1} in
                $'\n') ;;
                '"'|'\'|'$'|'`') w+=${s:i+1:1} ;;
                *) w+="\\${s:i+1:1}" ;;
              esac
              i=$((i + 2)) ;;
            '$'|'`') _gc_sub ;;
            *) break ;;
          esac
        done ;;
      '\')
        [ "${s:i+1:1}" = $'\n' ] || { w+=${s:i+1:1}; inw=1; }
        i=$((i + 2)) ;;
      '$')
        if [ "${s:i:2}" = "\$'" ]; then        # $'…': up to the next unescaped '
          j=$((i + 2))
          while [ "$j" -lt "$n" ]; do
            _GC_BUDGET=$((_GC_BUDGET - u))     # each ${s:j:1} copies the string
            if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); j=$n; break; fi
            [ "${s:j:1}" = "'" ] && break
            [ "${s:j:1}" = '\' ] && j=$((j + 1))
            j=$((j + 1))
          done
          _R=${s:i+2:j-i-2}
          case $_R in *\\[uUc\'\"?]*) _gc_ansi "$_R" ;; esac
          # its escapes: $'\x67it' is git (a builtin, no fork). A \x with no digit stays as it is,
          # and printf's warning about it is dropped
          printf -v _R '%b' "$_R" 2>/dev/null
          w+=$_R; inw=1; i=$((j + 1))
        elif [ "${s:i:2}" = '$"' ]; then       # $"…" (a translated string) is "…"
          i=$((i + 1))
        else
          _gc_sub
        fi ;;
      '`') _gc_sub ;;
      ';') _gc_op ';'; i=$((i + 1)) ;;
      '&')
        case ${s:i+1:1} in
          '&') _gc_op '&&'; i=$((i + 2)) ;;
          '>') _gc_end; pend=r; i=$((i + 2)); [ "${s:i:1}" = '>' ] && i=$((i + 1)) ;;
          *) _gc_op '&'; i=$((i + 1)) ;;
        esac ;;
      '|')
        case ${s:i+1:1} in
          '|') _gc_op '||'; i=$((i + 2)) ;;
          '&') _gc_op '|'; i=$((i + 2)) ;;
          *) _gc_op '|'; i=$((i + 1)) ;;
        esac ;;
      '(')
        # a group attached to word text stays in the word up to its matching ): zsh's git(N)
        # and (gi|xx)t, extglob's @(git), a regex ^(a|b)$. Not after =, $, < or > (arr=(…),
        # <(…)), not an empty () (f() { …; }), and not after a word that is exactly a reserved
        # word of bash or zsh, a zsh precommand modifier or ! (then(…), in(x), for((…)),
        # coproc(…), !(…)): there it opens a subshell or arithmetic, as it does in the shell.
        # The whole list, not the words a probe found: a word missing here hides its group.
        g=0
        if [ "$inw" = 1 ] && [ "${s:i+1:1}" != ')' ]; then
          case $w in
            *[=\$\<\>]) ;;
            '!'|case|coproc|do|done|elif|else|'esac'|fi|for|function|if|in|select|then|time|until|while|'{'|'}'|'[['|']]') ;;
            foreach|end|repeat|nocorrect|noglob|builtin|command|exec|declare|export|float|integer|local|readonly|typeset) ;;
            *) g=1 ;;
          esac
        fi
        if [ "$g" = 1 ]; then
          d=1; j=$((i + 1))
          while [ "$d" -gt 0 ] && [ "$j" -lt "$n" ]; do
            _GC_BUDGET=$((_GC_BUDGET - u))     # each ${s:j:1} copies the string
            if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); break; fi
            case ${s:j:1} in
              '(') d=$((d + 1)) ;;
              ')') d=$((d - 1)) ;;
              '\') j=$((j + 1)) ;;
            esac
            j=$((j + 1))
          done
          if [ "$d" = 0 ]; then w+=${s:i:j-i}; i=$j; continue; fi   # unmatched: an operator
        fi
        _gc_op '('; depth=$((depth + 1)); i=$((i + 1)) ;;
      ')')
        if [ "$emit" = 0 ] && [ "$depth" = 0 ]; then _gc_end; _P=$((i + 1)); return 0; fi
        _gc_op ')'; depth=$((depth - 1)); i=$((i + 1)) ;;
      '<'|'>')
        if [ "$inw" = 1 ] && [[ $w =~ ^[0-9]+$ ]]; then w=''; inw=0; else _gc_end; fi  # 2>: an fd
        case ${s:i:3} in
          '<<<') pend=b; i=$((i + 3)) ;;
          '<<-') pend=H; i=$((i + 3)) ;;
          *)
            case ${s:i:2} in
              '<<') pend=h; i=$((i + 2)) ;;
              '<('|'>(') _gc_capture ;;
              '>>'|'>&'|'<&'|'<>'|'>|') pend=r; i=$((i + 2)) ;;
              *) pend=r; i=$((i + 1)) ;;
            esac ;;
        esac ;;
      *)
        _gc_upto "$i" "$_GC_SPECIAL"
        [ -n "$_R" ] || _R=$c
        case $_R in *'{'*) br=1 ;; esac        # an unquoted {: _gc_end expands the word
        w+=$_R; inw=1; i=$((i + ${#_R})) ;;
    esac
  done
  _gc_end; _P=$((n + 1))
}

# _gc_path <base> <path>: resolve <path> against <base> into _GC_R; _GC_ABS=1 when
# the result does not depend on <base>. Fails for a path whose value is not known
# here ($VAR other than $HOME, a substitution).
# ranger: shortcut — callers then keep the previous directory (the session's repo,
# the pre-parser behaviour) instead of tracking assignments made in the command.
# Upgrade (track `VAR=…; cd $VAR`) when a gate judges the wrong repo because of it.
_gc_path() {
  local p=$2
  case $p in
    \~|\~/*) p=$HOME${p#\~} ;;
    '$HOME'|'$HOME/'*) p=$HOME${p#\$HOME} ;;
    '${HOME}'|'${HOME}/'*) p=$HOME${p#\$\{HOME\}} ;;
  esac
  case $p in *'$'*) return 1 ;; esac
  case $p in
    '') _GC_R=$1; _GC_ABS=0 ;;
    /*|[A-Za-z]:[\\/]*) _GC_R=$p; _GC_ABS=1 ;;
    *) _GC_R=$1/$p; _GC_ABS=0 ;;
  esac
}

# _gc_hookspath <key[=value]>: is the key core.hooksPath, in any letter case?
_gc_hookspath() {
  case ${1%%=*} in [cC][oO][rR][eE].[hH][oO][oO][kK][sS][pP][aA][tT][hH]) return 0 ;; esac
  return 1
}

# _gc_git <arg>...: record one git invocation (in _gc_cmd's dir; known as _gc_cmd's).
# Fails when the words hold no subcommand.
_gc_git() {
  local d=$dir k=$known gd='' wt='' hp=0 a args=''
  while [ $# -gt 0 ]; do
    case $1 in
      -C|-c|--git-dir|--work-tree|--namespace|--config-env|--attr-source)
        [ $# -ge 2 ] || return 1
        case $1 in
          -c|--config-env) _gc_hookspath "$2" && hp=1 ;;
          -C)                                   # each -C is relative to the one before
            if _gc_path "$d" "$2"; then d=$_GC_R; [ "$_GC_ABS" = 0 ] || k=1; else k=0; fi ;;
          --git-dir) gd=$2 ;;
          --work-tree) wt=$2 ;;
        esac
        shift 2 ;;
      --git-dir=*) gd=${1#*=}; shift ;;
      --work-tree=*) wt=${1#*=}; shift ;;
      --config-env=*) _gc_hookspath "${1#*=}" && hp=1; shift ;;
      -*) shift ;;
      *) break ;;
    esac
  done
  [ $# -gt 0 ] || return 1
  # a relative --git-dir / --work-tree is relative to the final -C directory
  if [ -n "$gd" ]; then
    if _gc_path "$d" "$gd"; then gd=$_GC_R; [ "$_GC_ABS" = 0 ] || k=1; else gd=''; k=0; fi
  fi
  if [ -n "$wt" ]; then _gc_path "$d" "$wt" && wt=$_GC_R || wt=''; fi
  GC_SUB[GC_N]=$1; shift
  for a in "$@"; do args+=$a$_GC_US; done
  GC_DIR[GC_N]=$d; GC_KNOWN[GC_N]=$k; GC_GITDIR[GC_N]=$gd; GC_WT[GC_N]=$wt; GC_ARGS[GC_N]=$args
  GC_HOOKSPATH[GC_N]=$hp; GC_VIA[GC_N]=$via; GC_ENV[GC_N]=$envs
  GC_N=$((GC_N + 1))
}

# _gc_base <word>: _R = the word without its folder. bash 3.2 takes the square of the length
# for ${w##*/}, so the last / or \ is found in 512-character windows read backwards from the
# end: a glob pattern as the last part (/usr/bin/[g…g]it) can be longer than a file name.
_gc_base() {
  local k=${#1} win
  _R=$1
  case $_R in *[\\/]*) ;; *) return 0 ;; esac
  while [ "$k" -gt 0 ]; do
    if [ "$k" -gt 512 ]; then win=${1:k-512:512}; else win=${1:0:k}; fi
    case $win in *[\\/]*) _R=${win##*[\\/]}${1:k}; return 0 ;; esac
    _GC_BUDGET=$((_GC_BUDGET - 1 - ${#1} / 8192))   # each window copies the word
    k=$((k - 512))
  done
}

# _gc_spells <word>: can the word, expanded, spell git, a shell or env? It holds each letter
# of git, of sh (bash, sh, zsh, dash, ksh) or of env in any letter case, or a glob character.
_gc_spells() {
  case $1 in *[*?[]*) return 0 ;; esac
  case $1 in *[Gg]*) case $1 in *[Ii]*) case $1 in *[Tt]*) return 0 ;; esac ;; esac ;; esac
  case $1 in *[Ss]*) case $1 in *[Hh]*) return 0 ;; esac ;; esac
  case $1 in *[Ee]*) case $1 in *[Nn]*) case $1 in *[Vv]*) return 0 ;; esac ;; esac ;; esac
  return 1
}

# _gc_is <word> <name>...: is the word, as a command word, one of the names? The one place
# that decides it for git, the shells and env. The word loses a leading = (zsh runs the
# path of git for =git), its folder and .exe, and is matched in any letter case (macOS finds
# GIT and BASH on its case-insensitive disk, Git Bash runs git.exe) and as a glob pattern, as
# the shell expands it: gi[t], /usr/bin/gi? and ?it are git. A word of only * and ? is a
# glob in argument position and is no name. [ and [[ match no name. A word that still holds a
# group, ( or ), and no whitespace (zsh's git(N) and (gi|xx)t, extglob's @(git)) is a pattern
# the parser does not match: it is every name, so it fails closed.
_gc_is() {
  local c=$1 n r=1
  # = and .exe are cut by offset: ${c#=} and ${c%.[Ee][Xx][Ee]} take time that grows with the
  # square of the word's length on bash 3.2
  case $c in =*) c=${c:1} ;; esac
  _gc_base "$c"; c=$_R
  if [ "${#c}" -ge 4 ]; then case ${c:${#c}-4} in .[Ee][Xx][Ee]) c=${c:0:${#c}-4} ;; esac; fi
  case $c in ''|*[!*?]*) ;; *) return 1 ;; esac
  case $c in *[\(\)]*) case $c in *[$' \t\n']*) ;; *) return 0 ;; esac ;; esac
  shift
  shopt -s nocasematch
  for n in "$@"; do
    # shellcheck disable=SC2053  # the word is a glob pattern on purpose
    if [[ $n == $c || $n.exe == $c ]]; then r=0; break; fi
  done
  shopt -u nocasematch
  return $r
}
_gc_is_git() { _gc_is "$1" git; }
_gc_is_shell() { _gc_is "$1" bash sh zsh dash ksh; }

# _gc_shell_words <k>: _GC_W = the words of _gc_unread's uw after index k that a shell there
# needs: its options with their values (-o NAME, -euo NAME, +O NAME, --rcfile FILE), then the
# -c string or the script word. So a shell behind an unread command gets only those.
_gc_shell_words() {
  local e=$(($1 + 1)) n=${#uw[@]} w v
  _GC_W=()
  while [ "$e" -lt "$n" ]; do
    w=${uw[e]}; e=$((e + 1)); v=0
    case $w in
      -|--) v=1 ;;                           # and the word after it
      --rcfile|--init-file) v=1 ;;
      --*) ;;
      [-+]?*) case $w in *[oO]) v=1 ;; esac ;;
      *) _GC_W+=("$w"); break ;;             # -c's string or the script word
    esac
    _GC_W+=("$w")
    if [ "$v" = 1 ] && [ "$e" -lt "$n" ]; then _GC_W+=("${uw[e]}"); e=$((e + 1)); fi
    case $w in -|--) break ;; esac
  done
}

# _gc_allexport <word>: does the word name zsh's or bash's allexport option? zsh ignores
# case and _ in option names, so the word counts when it contains allexport once _ and - are
# taken out and case is ignored: ALL_EXPORT, noallexport, --all-export, options[allexport]=on.
_gc_allexport() {
  _gc_tr u "$1"
  case $_R in *[Aa][Ll][Ll][Ee][Xx][Pp][Oo][Rr][Tt]*) return 0 ;; esac
  return 1
}
# _gc_ax <word>...: allexport is on in the scope when a word names it (_gc_allexport). Called
# where the command word is known: never for a git call's own arguments or those of echo and
# printf. A word with whitespace in it came from quotes and is data (a title, a message).
_gc_ax() {
  local a
  for a in "$@"; do
    case $a in *[Xx]*) ;; *) continue ;; esac
    case $a in *[$' \t\n']*) continue ;; esac
    _gc_allexport "$a" && allexp=1
  done
  return 0
}

# _gc_shell <arg>...: a shell's arguments. After the options (-o NAME and the like take
# their value, also at the end of a cluster: -euo pipefail), the string of -c is parsed.
# A shell with -s or with no script word reads its heredoc or here-string. A cluster with
# a or k, -o allexport in any spelling, --allexport and -o keyword start the script under
# allexport (set -a), k and keyword under set -k too.
# Runs in _gc_simple's envs and via.
_gc_shell() {
  local b c=0 s=0 ax=0 k=0
  while [ $# -gt 0 ]; do
    case $1 in
      -|--) shift; break ;;
      --rcfile|--init-file) shift ;;
      --*) _gc_allexport "$1" && ax=1
           case $1 in *[\$\`]*) ax=1 ;; esac ;;   # an option built by a substitution
      [-+]?*)
        case $1 in -*c*) c=1 ;; esac
        case $1 in -*s*) s=1 ;; esac
        case $1 in *a*|*[\$\`]*) ax=1 ;; esac
        case $1 in *k*) ax=1; k=1 ;; esac
        case $1 in
          *[oO])
            _gc_allexport "${2-}" && ax=1
            [ "${2-}" = keyword ] && { ax=1; k=1; }
            case ${2-} in *[\$\`]*) ax=1 ;; esac
            shift ;;
        esac ;;
      *) break ;;
    esac
    [ $# -gt 0 ] && shift
  done
  if [ "$c" = 1 ]; then
    [ $# -gt 0 ] && _gc_cmd "$1" "$dir" $((depth + 1)) "$known" "$envs" "$via" "$ax" "$k"
    return 0
  fi
  if [ $# -eq 0 ] || [ "$s" = 1 ]; then      # script on stdin: its heredoc / here-string
    for b in "${bodies[@]}"; do _gc_cmd "$b" "$dir" $((depth + 1)) "$known" "$envs" "$via" "$ax" "$k"; done
  fi
}

# _gc_names <word>...: a word that names HOME, PATH, XDG_CONFIG_HOME or a GIT_ variable
# outside the pass list changes it for every commit and push in the scope. The name counts
# where it stands on its own in the word: no letter, digit, _, . or / right before or after
# it and no $ or ${ in front (`read HOME`, `HOME=x`, `r=HOME`, `{HOME,X}`, `HOME[0]=x`, but
# not `$HOME/x`, `PATH.md`, `MYHOME`). It also counts attached to an option letter
# (`printf -vHOME`). zsh's array path is PATH: path=, path+= and path[ at the start of a word.
# A word with whitespace is skipped (quoted text, a title), unless it starts with an
# assignment. _gc_envcmd reads every argument of an export command by itself.
# Linear: ${ becomes $ and every other character outside A-Za-z0-9_./$ a space (_gc_tr f),
# and a field counts when it is the name, or the name with a $ after it (HOME$x).
_gc_names() {
  local w f seen
  local -a nw=("$@")
  set --                                     # a function call costs the length of "$@"
  for w in "${nw[@]}"; do
    case $w in path=*|path+=*|'path['*) _gc_name PATH ;; esac
    case $w in *HOME*|*PATH*|*GIT_*) ;; *) continue ;; esac
    # a word with whitespace came from quotes and is data (a title, a body), unless it starts
    # with an assignment (HOME="/a b"). _gc_envcmd reads the arguments of an export command.
    case $w in
      *[$' \t\n']*) [[ $w =~ $_GC_ASSIGN ]] || continue ;;
    esac
    case $w in                               # attached to an option letter: printf -vHOME, read -aPATH
      -*[A-Za-z]HOME|-*[A-Za-z]PATH) _gc_name "${w:${#w}-4}" ;;
      -*[A-Za-z]GIT_*) [ "${#w}" -le 256 ] && _gc_name "GIT_${w##*GIT_}" ;;   # ##* costs the square of the length
    esac
    _gc_tr f "$w"
    seen=' '
    # shellcheck disable=SC2086  # split on purpose: the fields hold no glob character
    for f in $_R; do
      f=${f%%\$*}
      case $f in HOME|PATH|XDG_CONFIG_HOME|GIT_*) ;; *) continue ;; esac
      case $f in *[./]*) continue ;; esac
      case $seen in *" $f "*) continue ;; esac   # each name once per word
      seen+="$f "
      _GC_BUDGET=$((_GC_BUDGET - 1 - ${#seen} / 128))   # the lists grow with each name
      if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); return 0; fi
      _gc_name "$f"
    done
  done
}
# _gc_xscan <a|p> <text>: an assignment inside an expansion, read in the current scope.
# a: the text of $(( … )), $[ … ] or a subscript, arithmetic: a counted name that stands on
# its own (no $, #, ! or name character before it) counts unless == follows it. HOME=0,
# HOME+=1 and HOME++ assign, a bare read of HOME in arithmetic is no daily command.
# p: the text of ${ … }: the parameter counts when :=, ::= (zsh) or = follows it, also after a
# subscript (${HOME::=/tmp}, ${path::=…}), and each subscript is read as in a (${a[HOME=0]}).
_GC_XNAME='(^|[^A-Za-z0-9_.$#!])(HOME|PATH|XDG_CONFIG_HOME|GIT_[A-Za-z0-9_]*)(.*)$'
_GC_XPARAM='^(HOME|PATH|XDG_CONFIG_HOME|GIT_[A-Za-z0-9_]*|path)(\[[^]]*\])?:{0,2}='
_gc_xscan() {
  local t=$2 n r
  if [ "$1" = p ]; then
    if [[ $t =~ $_GC_XPARAM ]]; then
      n=${BASH_REMATCH[1]}; [ "$n" = path ] && n=PATH
      _gc_name "$n"
    fi
    case $t in *'['*) t=${t#*\[} ;; *) return 0 ;; esac
  fi
  while [[ $t =~ $_GC_XNAME ]]; do
    _GC_BUDGET=$((_GC_BUDGET - 1 - ${#t} / 1024))   # each match copies the rest
    if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); return 0; fi
    n=${BASH_REMATCH[2]}; t=${BASH_REMATCH[3]}
    case $t in [A-Za-z0-9_]*) t=${t#"${t%%[!A-Za-z0-9_]*}"}; continue ;; esac   # part of a longer name
    r=${t#"${t%%[!$' \t']*}"}
    case $r in ==*) continue ;; esac
    _gc_name "$n"
  done
}

# _gc_name <word>: add it to the scope's envc when it is such a name. A subscript is
# cut off: HOME[0]=x sets HOME.
_gc_name() {
  local n=${1%%\[*}
  case $n in ''|*[!A-Za-z0-9_]*) return 0 ;; esac
  if _gc_env_live "$n"; then _gc_env_add "$envc" "$n"; envc=$_GC_E; fi
}

# _gc_run <command word> <arg>...: dispatch on the command word without its folder.
_gc_run() {
  local full=$1 cmd _R a
  _gc_base "$1"; cmd=$_R; shift
  if _gc_is_git "$cmd"; then
    _gc_git "$@"
    # a word with a group is read as git (_gc_is), but it may be another command (nice(1),
    # ./do(1)): with a git word next, the call is also read from there as behind an unread command
    case $cmd in *[\(\)]*) [ $# -gt 0 ] && _gc_is_git "$1" && _gc_unread "$cmd" "$@" ;; esac
    return 0
  fi
  case $cmd in echo) return 0 ;; esac        # its words are data
  # the string of a child shell is read by its own parse, not by _gc_names
  if _gc_is_shell "$cmd"; then _gc_ax "$@"; _gc_shell "$@"; return 0; fi
  # -p gives a variable no value (declare -p HOME, export -p) when every option is exactly -p
  # and no word holds = or a substitution: export -p HOME=/x and local -p HOME=/x set HOME in
  # bash. Bash's export -p NAME still exports NAME, so export -p GIT_DIR; git commit gets no
  # decision, as on main, and so does a name set through a variable (printf -v "$x") before
  # it. With an assignment in front of the command word (pre, from _gc_simple) the command
  # keeps the old reading, so the names after -p are read as changed (R86): GIT_DIR=/g export
  # -p GIT_DIR asks. The assignment itself is not read: GIT_DIR=/g export -p gets no decision.
  case $cmd in
    export|declare|typeset|readonly|local)
      case " $* " in *' -p '*)
        for a in "$@"; do case $a in -p) ;; -*|+*|*[=\$\`]*) a=''; break ;; esac; done
        [ -n "${a-}" ] && [ -z "${pre-}" ] && return 0 ;;
      esac ;;
  esac
  case $cmd in
    cd|pushd|for|select|case|export|declare|typeset|readonly|local|integer|float|unset|set) _gc_names "$@"; _gc_ax "$@" ;;
    setopt|unsetopt) _gc_ax "$@" ;;          # an unread command's words: _gc_unread
  esac
  case $cmd in
    cd|pushd)
      while [[ $1 == -?* ]]; do shift; done
      if [ $# -eq 0 ]; then dir=$HOME; known=1
      elif [ "$1" != - ] && _gc_path "$dir" "$1"; then dir=$_GC_R; [ "$_GC_ABS" = 0 ] || known=1
      else known=0; fi ;;
    eval)                                    # the same scope: its changes and set -a last
      _gc_cmd "$*" "$dir" $((depth + 1)) "$known" "$envs" "$via" "$allexp" "$kw"
      _gc_env_merge "$_GC_ENVC"
      [ "$_GC_AX" = 1 ] && allexp=1; [ "$_GC_KW" = 1 ] && kw=1 ;;
    printf)                                  # data, but for the name of -v
      case ${1-} in -v) _gc_name "${2-}" ;; -v?*) _gc_name "${1#-v}" ;; esac ;;
    for|select|case) ;;                      # their words are data, but for _gc_names
    export|declare|typeset|readonly|local|integer|float|unset|set|setopt|unsetopt) _gc_envcmd "$cmd" "$@" ;;
    shopt)                                   # shopt -o -s keyword is set -k (allexport: _gc_cmd)
      case " $* " in *' keyword '*) allexp=1; kw=1 ;; esac
      case "$*" in *[\$\`]*) allexp=1 ;; esac   # an option built by a substitution
      _gc_unread "$cmd" "$@" ;;
    *)
      _gc_names "$full"                      # HOME[0]=x is a command word here
      _gc_unread "$cmd" "$@" ;;
  esac
}

# _gc_unread <name> <word>...: a command the parser does not read through. Its options
# are not known, so every later word `git` may start the call, and every shell word is read
# as a shell. A git word whose next words (up to the next git word) hold a subcommand, or
# end in an option of git that waits for its value, records a call with every word after
# it: `sudo git push origin git --force` is one force push. A git word with only options
# after it records nothing, its words are already in the call before. Each such call
# costs its words from the work budget, so `sudo git x git x …` stays bounded. A shell
# takes only the words it needs (_gc_shell_words). The words before the first git word,
# outside a shell's words, go through _gc_names. With the name env (from _gc_simple), or at
# the first word env, the string of -S is read once (_gc_env_split). The calls carry the
# name (or the caller's, when the whole string already runs behind one), with every
# character outside A-Za-z0-9._+- shown as ?.
# It never calls _gc_unread or _gc_run directly. bash copies "$@" on each function call, and
# a slice walks the list from its start, so the words sit in arrays and "$@" is emptied.
_gc_unread() {
  local via=$via w k n p=-1 st='' e=0 ns=0
  if [ -z "$via" ]; then _gc_tr n "$1"; via=$_R; fi
  [ "$1" = env ] && e=1
  shift
  local -a uw=("$@") _GC_W=()
  set --
  n=${#uw[@]}
  _GC_BUDGET=$((_GC_BUDGET - n))
  [ "$e" = 1 ] && _gc_env_split "${uw[@]}"
  for ((k = 0; k < n; k++)); do
    if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); return 0; fi
    w=${uw[k]}
    if _gc_is_git "$w"; then
      if [ "$st" = v ]; then                 # git -C git push: this word is the value
        _GC_BUDGET=$((_GC_BUDGET - n + p)); _gc_git "${uw[@]:p+1}"
      fi
      p=$k; st=o; continue
    fi
    case $st in                              # the options of git after its word, as _gc_git reads them
      o)
        case $w in
          -C|-c|--git-dir|--work-tree|--namespace|--config-env|--attr-source) st=v ;;
          -*) ;;
          *) st=s; _GC_BUDGET=$((_GC_BUDGET - n + p)); _gc_git "${uw[@]:p+1}" ;;
        esac ;;
      v) st=o ;;
    esac
    if [ "$e" = 0 ] && _gc_is "$w" env; then # the first env: `sudo env -S 'git …'` (R44)
      e=1; _gc_env_split "${uw[@]:k+1}"
    fi
    if _gc_is_shell "$w"; then
      _gc_shell_words "$k"; _gc_shell "${_GC_W[@]}"
      [ "$p" -lt 0 ] && ns=$((k + 1 + ${#_GC_W[@]}))
    elif [ "$p" -lt 0 ] && [ "$k" -ge "$ns" ]; then
      _gc_names "$w"
      case $w in *[Xx]*) _gc_ax "$w" ;; esac
    fi
  done
  return 0
}

# _gc_timeout <arg>...: are the words after `timeout` its options and a duration? Sets
# _GC_K to the number of words they take. Only the grammar below passes.
_gc_timeout() {
  _GC_K=0
  while [ $# -gt 0 ]; do
    case $1 in
      -k|--kill-after|-s|--signal) [ $# -ge 2 ] || return 1; shift 2; _GC_K=$((_GC_K + 2)) ;;
      -k?*|-s?*|--kill-after=*|--signal=*|-f|--foreground|-p|--preserve-status|-v|--verbose)
        shift; _GC_K=$((_GC_K + 1)) ;;
      *) [[ $1 =~ $_GC_DURATION ]] || return 1; _GC_K=$((_GC_K + 1)); return 0 ;;
    esac
  done
  return 1                                   # no duration word
}

# _gc_nice <arg>...: are the leading -words after `nice` its options? Sets _GC_K.
_gc_nice() {
  _GC_K=0
  while [[ $1 == -* ]]; do
    case $1 in
      -n|--adjustment) [[ $2 =~ ^-?[0-9]+$ ]] || return 1; shift 2; _GC_K=$((_GC_K + 2)) ;;
      *)
        [[ $1 =~ $_GC_NICENESS ]] || return 1
        shift; _GC_K=$((_GC_K + 1)) ;;
    esac
  done
}

# The variables an agent sets for a commit or push that change no config source, no repo
# and no hook. Any other name changed in a commit's or push's environment asks.
_GC_ENV_PASS=' GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_AUTHOR_DATE GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL GIT_COMMITTER_DATE GIT_EDITOR GIT_SEQUENCE_EDITOR EDITOR VISUAL GIT_PAGER PAGER GIT_TERMINAL_PROMPT GIT_TRACE GIT_TRACE_PACKET GIT_TRACE_PERFORMANCE GIT_TRACE_SETUP GIT_CURL_VERBOSE GIT_OPTIONAL_LOCKS GIT_MERGE_AUTOEDIT GIT_SSH GIT_SSH_COMMAND GIT_ASKPASS SSH_ASKPASS SSH_AUTH_SOCK LANG LC_ALL LC_CTYPE LC_MESSAGES TZ TERM NO_COLOR '

# _gc_env_add <list> <name>: _GC_E = the list plus the name, unless the name is on the
# pass list (a valid name, spelled exactly). The name is stored with every character
# outside A-Za-z0-9._+- as ?, except the fixed entries `env -i` (an emptied environment)
# and `set -a` (allexport), which no name can spell. A name can repeat: the gate shows
# each once, and a check here would cost the length of the list per name.
_gc_env_add() {
  local s=$2
  _GC_E=$1
  case $2 in
    ''|*[!A-Za-z0-9_]*) ;;
    *) case $_GC_ENV_PASS in *" $2 "*) return 0 ;; esac ;;
  esac
  case $s in 'env -i'|'set -a') ;; *) _gc_tr n "$s"; s=$_R ;; esac
  _GC_E=${1:+$1, }$s
}
# _gc_envs_add <name>: the same for _gc_simple's envs, the environment of this one call.
_gc_envs_add() { _gc_env_add "$envs" "$1"; envs=$_GC_E; }

# _gc_env_live <name>: a name git reads its config, its repo or its programs from. An
# assignment that stands alone reaches git only when the name is already exported, which
# the parser cannot see, so it counts for these names.
_gc_env_live() {
  case $1 in HOME|PATH|XDG_CONFIG_HOME|GIT_*) return 0 ;; esac
  return 1
}

# _gc_env_addall <list> <entries>: _GC_E = the list plus each entry of the second list.
_gc_env_addall() {
  local l=$2 n
  _GC_E=$1
  while [ -n "$l" ]; do
    n=${l%%, *}; l=${l#"$n"}; l=${l#, }
    _gc_env_add "$_GC_E" "$n"
  done
}
# _gc_env_merge <entries>: add them to the scope's envc.
_gc_env_merge() { _gc_env_addall "$envc" "$1"; envc=$_GC_E; }

# _gc_envcmd <command> <arg>...: set, setopt, unsetopt, export, declare, typeset, readonly,
# local, integer, float, unset. Adds the names they export or change to the scope's envc.
# An option cluster of set, setopt or unsetopt with a or k sets allexp (allexport by its
# name is read by _gc_cmd), k and -o keyword set kw too. An argument that is no option and
# has no readable name (`$(echo HOME=/x)`) counts as a change: the parser cannot tell
# which name it sets.
_gc_envcmd() {
  local cmd=$1 a n x=0 opts=1; shift
  case $cmd in
    set|setopt|unsetopt)
      while [ $# -gt 0 ]; do
        case $1 in
          [-+]*[\$\`]*) allexp=1 ;;          # an option built by a substitution: fails closed
          [-+][A-Za-z]*)
            case $1 in *[ak]*) allexp=1 ;; esac
            case $1 in *k*) kw=1 ;; esac
            case $1 in                       # -o NAME, also at the end of a cluster: -eo NAME
              *o)
                [ $# -ge 2 ] || return 0
                [ "$2" = keyword ] && { allexp=1; kw=1; }
                case $2 in *[\$\`]*) allexp=1 ;; esac
                shift ;;
            esac ;;
          *) [ "$cmd" = set ] && return 0    # set: -- and positional words, setopt: names
             case $1 in *[\$\`]*) allexp=1 ;; esac ;;
        esac
        shift
      done
      return 0 ;;
  esac
  [ "$cmd" = export ] && x=1
  local -a ew=("$@")
  set --                                     # a function call costs the length of "$@"
  for a in "${ew[@]}"; do
    if [ "$opts" = 1 ]; then
      case $a in
        --) opts=0; continue ;;
        -*[!A-Za-z]*|+*[!A-Za-z]*) ;;        # not an option: an argument
        -?*) case $a in *x*) x=1 ;; esac; continue ;;
        +?*) continue ;;
      esac
    fi
    n=${a%%=*}; n=${n%+}; n=${n%%\[*}
    if [[ $n =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      if [ "$cmd" = unset ] || [ "$x" = 0 ]; then _gc_env_live "$n" || continue; fi
    fi
    _gc_env_add "$envc" "${n:-?}"; envc=$_GC_E
  done
}

# _gc_env_split <word>...: behind an env with an option the parser does not read, the first
# word that carries -S or --split-string. The option is cut off, and its string (the rest of
# the word, or the next word) is split into words and read with the words after it as one
# env command: `env -Sgit push --force` is `env git push --force`, `env -iS'git …'` is
# `env -i git …`. env reads escapes in the string (\_ is a space), so every backslash pair
# becomes a space first: a word break more can add a git word, never hide one. It counts
# as one level of nesting.
_gc_env_split() {
  local w str pre='' t depth=$((depth + 1)) inh=$envs cvia=${via:-env} dyn=0
  local -a _T=() sw=()
  while [ $# -gt 0 ]; do
    w=$1; shift
    case $w in
      --s*=*) str=${w#*=} ;;
      --s*) [ $# -gt 0 ] || return 0; str=$1; shift ;;
      -*S*)
        pre=${w%%S*}; str=${w#*S}
        if [ -z "$str" ]; then [ $# -gt 0 ] || return 0; str=$1; shift; fi ;;
      # a word built by a substitution can be -S ($(echo -S)): from there on a word that
      # holds the text git is read as the command string
      *[\$\`]*) dyn=1; continue ;;
      --*) continue ;;
      *[Gg][Ii][Tt]*) [ "$dyn" = 1 ] || continue; str=$w ;;
      *) continue ;;
    esac
    if [ "$depth" -gt 8 ]; then _gc_has_git "$str" && GC_DEEP=$((GC_DEEP | 1)); return 0; fi
    _gc_tr b "$str"
    _gc_tok "$_R" 0 1
    for t in "${_T[@]}"; do case $t in W*) sw+=("${t:1}") ;; esac; done
    [ "$pre" = - ] && pre=''
    if [ -n "$pre" ]; then _gc_simple env "$pre" "${sw[@]}" "$@"; else _gc_simple env "${sw[@]}" "$@"; fi
    return 0
  done
}

# _gc_simple <word>...: one simple command (reads and moves _gc_cmd's dir, known,
# envc, allexp and kw, reads its bodies). Each round of the loop past the prefixes costs
# the words left from the work budget.
_gc_simple() {
  local envs=$inh via=$cvia c b pre=''
  while [ $# -gt 0 ]; do                     # keywords, NAME=value, wrappers
    # allexport named by a prefix, a wrapper or the command word: options[allexport]=on
    case $1 in *[Xx]*) _gc_ax "$1" ;; esac
    if [[ $1 =~ $_GC_ASSIGN ]]; then         # before the folder is cut off
      b=${BASH_REMATCH[1]}; pre+="$b "; shift
      # _gc_envs_add, inline: a function call here costs the length of "$@"
      case $_GC_ENV_PASS in *" $b "*) ;; *) envs=${envs:+$envs, }$b ;; esac
      continue
    fi
    _GC_BUDGET=$((_GC_BUDGET - $#))
    if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); return 0; fi
    _gc_base "$1"; c=$_R
    # a group: _gc_run reads it as git (_gc_is). Its text can set a name (x((HOME=1))), so it
    # goes through the name scan first
    case $c in *[\(\)]*) _gc_names "$1"; break ;; esac
    if _gc_is "$1" env; then c="env"; fi
    case $c in
      '!'|'{'|'}'|if|then|else|elif|fi|do|done|while|until) shift ;;
      coproc)                                # coproc NAME { …; }: the name goes too, and
        shift                                # it sets the variable NAME (coproc HOME { …; })
        case $2 in '{'|while|until|if|for|select|case|'[['|'(('*) _gc_names "$1"; shift ;; esac ;;
      function) _GC_FNS+=" ${2-} "; shift; [ $# -gt 0 ] && shift ;;
      exec)                                  # exec -c empties the environment like env -i
        shift
        while [[ $1 == -* ]]; do
          case $1 in
            -c) _gc_envs_add 'env -i'; shift ;;
            -l) shift ;;
            -a) [ $# -ge 2 ] || { _gc_unread exec "$@"; return 0; }; shift 2 ;;
            *) _gc_unread exec "$@"; return 0 ;;
          esac
        done ;;
      command|time)                          # command -p -v -V, time -p
        shift
        while [[ $1 == -* ]]; do
          case $c$1 in
            command-p|command-v|command-V|time-p) shift ;;
            *) _gc_unread "$c" "$@"; return 0 ;;
          esac
        done ;;
      builtin|nohup)                         # no option of theirs is read
        shift
        if [[ $1 == -* ]]; then _gc_unread "$c" "$@"; return 0; fi ;;
      timeout|gtimeout|nice)                 # outside their grammar they are unread
        if [ "$c" = nice ]; then _gc_nice "${@:2}"; else _gc_timeout "${@:2}"; fi \
          || { _gc_unread "$c" "${@:2}"; return 0; }
        shift $((_GC_K + 1)) ;;
      env)                                   # _gc_is: any spelling of env, it reads -S
        shift
        while [ $# -gt 0 ]; do
          case $1 in
            -i|-|--ignore-environment) b='env -i'; shift ;;
            -u|--unset) [ $# -ge 2 ] || { _gc_unread env "$@"; return 0; }
              b=$2; shift 2 ;;
            -u?*) b=${1#-u}; shift ;;
            --unset=*) b=${1#*=}; shift ;;
            -v|-0|--debug|--null) shift; continue ;;
            -*) _gc_unread env "$@"; return 0 ;;   # it reads the string of -S once
            *)
              if [[ $1 =~ $_GC_ASSIGN ]]; then b=${BASH_REMATCH[1]}; shift
              else
                # an option built by a substitution ($(echo -S)): env is unread
                case $1 in *[\$\`]*) _gc_unread env "$@"; return 0 ;; esac
                break
              fi ;;
          esac
          # _gc_envs_add, inline: a function call here costs the length of "$@"
          case $b in
            'env -i') envs=${envs:+$envs, }$b ;;
            ''|*[!A-Za-z0-9_]*) _gc_tr n "$b"; b=$_R; envs=${envs:+$envs, }${b:-?} ;;
            *) case $_GC_ENV_PASS in *" $b "*) ;; *) envs=${envs:+$envs, }$b ;; esac ;;
          esac
        done ;;
      *) break ;;
    esac
  done
  if [ $# -eq 0 ]; then                      # only assignments: they stand alone
    for b in $pre; do
      [ "$b" = path ] && b=PATH              # zsh: path=(…) and path+=(…) set PATH
      if _gc_env_live "$b"; then _gc_env_add "$envc" "$b"; envc=$_GC_E; fi
    done
    return 0
  fi
  # a prefix on a command that may be a function of this command, or on eval, whose body
  # may call one: gc_parse decides once every function is known (R57). Recorded here for
  # every command word, before it is dispatched.
  if [ -n "$envs" ]; then _GC_PFN+=("$1"); _GC_PENV+=("$envs"); fi
  _gc_run "$@"
}

# _gc_cmd <string> <dir> <depth> [<known>] [<inh>] [<cvia>] [<allexp>] [<kw>]: parse a
# command string that runs in <dir>, one scope. known=0 when <dir> is only the fallback for
# a path not known here. inh: the names changed for the whole string by its caller, cvia:
# the unread command the whole string runs behind, allexp: 1 under `set -a`, kw: 1 under
# `set -k`.
# A change made at the level of the scope (export, a counted assignment, unset, a name
# word, allexport) counts for every call in it, before or after it in the text, also in a
# $( … ) or a shell inside it: a loop or a function can run the call after the change. So
# it is added to those calls when the scope ends. A $( … ) is a scope of its own, eval
# shares its caller's. allexport is on when a word of the scope names it (_gc_allexport) or
# a cluster turned it on, and then every call in the scope gets the entry `set -a`: the
# parser does not follow which names the scope assigns or reads. Leaves the scope's changes
# in _GC_ENVC, its allexport and set -k in _GC_AX and _GC_KW.
# Past depth 8 nothing is parsed: GC_DEEP=1 when the string holds the text git. Its tokens
# cost the work budget.
_gc_cmd() {
  if [ "$3" -gt 8 ] || [ "$_GC_BUDGET" -le 0 ]; then
    if [ "$3" -gt 8 ]; then _gc_has_git "$1" && GC_DEEP=$((GC_DEEP | 1)); else GC_DEEP=$((GC_DEEP | 2)); fi
    _GC_ENVC=''; _GC_AX=0; _GC_KW=0; return 0
  fi
  local dir=$2 depth=$3 known=${4:-1} inh=${5-} cvia=${6-} allexp=${7:-0} kw=${8:-0}
  local envc='' from=$GC_N t top j a w q1='' q2=''
  local -a _T=() words=() stack=() bodies=()
  _gc_tok "$1" 0 1
  _GC_BUDGET=$((_GC_BUDGET - ${#_T[@]}))
  for t in "${_T[@]}" 'O;'; do
    case $t in
      W*) words+=("${t:1}") ;;
      S*) _gc_cmd "${t:1}" "$dir" $((depth + 1)) "$known" "$inh" "$cvia" "$allexp" "$kw" ;;
      H*) bodies+=("${t:1}") ;;
      X*) _gc_xscan "${t:1:1}" "${t:2}" ;;
      O*)
        [ ${#words[@]} -gt 0 ] && _gc_simple "${words[@]}"
        words=(); bodies=()
        case $t in
          'O(') stack+=("$known$dir") ;;           # known (one digit), then the dir
          'O)')
            # NAME ( ): a function definition, for a NAME=value prefix on its call (gc_parse)
            if [ "$q1" = 'O(' ]; then case $q2 in W?*) _GC_FNS+=" ${q2:1} " ;; esac; fi
            if [ ${#stack[@]} -gt 0 ]; then
              top=${stack[${#stack[@]}-1]}; unset "stack[${#stack[@]}-1]"
              known=${top:0:1}; dir=${top:1}
            fi ;;
        esac ;;
    esac
    q2=$q1; q1=$t
  done
  [ "$allexp" = 1 ] && envc=${envc:+$envc, }'set -a'
  if [ -n "$envc" ] || [ "$kw" = 1 ]; then
    # each call gets the list: its calls times its length (8 bytes a name) cost the budget
    _GC_BUDGET=$((_GC_BUDGET - (GC_N - from) * (1 + ${#envc} / 8)))
    if [ "$_GC_BUDGET" -le 0 ]; then GC_DEEP=$((GC_DEEP | 2)); from=$GC_N; fi
    for ((j = from; j < GC_N; j++)); do      # appended as it is: a name can repeat, the gate shows it once
      [ -n "$envc" ] && GC_ENV[j]=${GC_ENV[j]:+${GC_ENV[j]}, }$envc
      [ "$kw" = 1 ] || continue              # set -k: a NAME=value argument is in its environment
      a=${GC_ARGS[j]}
      while [ -n "$a" ]; do
        w=${a%%"$_GC_US"*}; a=${a#*"$_GC_US"}
        if [[ $w =~ $_GC_ASSIGN ]]; then _gc_env_add "${GC_ENV[j]}" "${BASH_REMATCH[1]}"; GC_ENV[j]=$_GC_E; fi
      done
    done
  fi
  _GC_ENVC=$envc; _GC_AX=$allexp; _GC_KW=$kw
}

# gc_parse <command> <session cwd>: find the git invocations. Sets GC_N and, per
# invocation, GC_SUB (subcommand), GC_DIR (directory git runs in), GC_KNOWN (0 when
# GC_DIR is only the fallback for a path not known here, else 1), GC_GITDIR and
# GC_WT (--git-dir / --work-tree, absolute, or empty), GC_ARGS (packed; gc_argv),
# GC_HOOKSPATH (1 when the invocation sets core.hooksPath for itself with -c or
# --config-env, else 0), GC_VIA (the unread command it runs behind, or empty), GC_ENV
# (the names changed in its environment that are not on the pass list, joined with
# ", ", or empty). GC_DEEP is a bit set (gc_deep): bit 1 when the command nests deeper than
# the parser reads and the part not read holds the text git, bit 2 when it holds more work than
# the budget, bit 4 when a brace word has more than 256 expansions (the rest is read).
# The work budget: the words handled across all levels (tokenizer steps, weighted by the
# length of the string, and heredocs, tokens of each scope, words of each simple command
# round, words an unread command reads or hands to a call, calls a scope's changes reach,
# weighted by their length). The longest test row (R43: sudo, 4,000 words git and a force
# push) costs 28,027. Spent, it sets GC_DEEP. The tokenizer stops at _GC_RESERVE, so the words
# it read are parsed from the rest, and it sets GC_DEEP only when the command it cut and the part
# it did not read can hold a git call (_gc_has_git). Every other place sets it when the budget reaches 0. The
# budget bounds the work, and the nesting limit of _gc_capture bounds the depth of the stack:
# 10,000 nested $( or $(( take under half a second, where 1,000 took 13.6 seconds without it.
_GC_BUDGET_MAX=40000
_GC_RESERVE=10000
_GC_BUDGET=$_GC_BUDGET_MAX
gc_parse() {
  local LC_ALL=C                             # byte offsets: no per-access UTF-8 scan
  GC_N=0; GC_SUB=(); GC_DIR=(); GC_KNOWN=(); GC_GITDIR=(); GC_WT=(); GC_ARGS=(); GC_HOOKSPATH=()
  GC_VIA=(); GC_ENV=(); GC_DEEP=0
  _GC_FNS=' '; _GC_PFN=(); _GC_PENV=(); _GC_BUDGET=$_GC_BUDGET_MAX; _GC_NEST=0
  local j k
  if _gc_has_git "$1"; then _gc_cmd "$1" "${2:-$PWD}" 0 1 '' '' 0 0; fi
  # `f() { git commit; }; HOME=/tmp f`: the prefix reaches the calls in the function's body.
  # The parser does not follow a call to its function, so the first prefix on a call of a
  # function defined in the command counts for every call.
  for ((j = 0; j < ${#_GC_PFN[@]}; j++)); do
    case $_GC_FNS in *" ${_GC_PFN[j]} "*) ;; *) continue ;; esac
    for ((k = 0; k < GC_N; k++)); do GC_ENV[k]=${GC_ENV[k]:+${GC_ENV[k]}, }${_GC_PENV[j]}; done
    break
  done
}

# _gc_has_git <string>: can the string hold a git call? It holds the text git in any letter
# case once quotes, backslashes and $ are taken out ("g"it, g\it, g$"i"t, and g\$\"i\"t, which
# a bash -c string turns into g$"i"t), a $'…' word, whose escapes can spell it ($'\x67it'), or
# a glob, brace or group character (gi[t], ?it, {g,}it, git(N)).
_gc_has_git() {
  case $1 in *[Gg][Ii][Tt]*|*"\$'"*|*[\[*?]*|*"{"*|*'('*) return 0 ;; esac
  case $1 in *[\"\'\\\$]*) ;; *) return 1 ;; esac
  _gc_tr q "$1"
  case $_R in *[Gg][Ii][Tt]*) return 0 ;; esac
  return 1
}

# gc_find <subcommand>: the indices of the invocations that run it, one per line.
gc_find() {
  local i
  for ((i = 0; i < GC_N; i++)); do
    if [ "${GC_SUB[i]}" = "$1" ]; then printf '%s\n' "$i"; fi
  done
}

# gc_known <i>: is the invocation's repo known (no variable path or `cd -` on the way)?
gc_known() { [ "${GC_KNOWN[$1]}" = 1 ]; }

# gc_via <i>: does the invocation run behind a command the parser does not read through?
gc_via() { [ -n "${GC_VIA[$1]}" ]; }

# gc_env <i>: does the command change the invocation's environment beyond the pass list?
gc_env() { [ -n "${GC_ENV[$1]}" ]; }

# gc_deep: is part of the command not read? GC_DEEP is a bit set: 1 when it nests deeper than the
# parser reads with the text git in the part not read, 2 when it holds more work than the budget,
# 4 when a brace word has more than 256 expansions (the word stays as it stands, the rest is read).
gc_deep() { [ "$GC_DEEP" != 0 ]; }

# gc_cut_commit <command> <session cwd>: for the commit gates (review, hygiene, pre-commit
# checks), which fail closed for a command cut at the budget. When the budget was spent (GC_DEEP
# bit 2, not bit 4) and the command text holds commit, also once quotes, backslashes and $ are
# taken out, a commit may sit in the part not read, so a commit
# with no arguments in the session's directory is added after the calls read. The security and
# git-hooks gates do not call it: the git-hooks gate asks for a spent budget by itself.
gc_cut_commit() {
  [ $((GC_DEEP & 2)) = 0 ] && return 0
  local _R=$1
  # spelled with quotes, backslashes or $ (c\ommit, co"mm"it): the text as the pre-filter reads it
  case $_R in *commit*) ;; *[\"\'\\\$]*) _gc_tr q "$1" ;; esac
  case $_R in *commit*) ;; *) return 0 ;; esac
  GC_SUB[GC_N]=commit; GC_DIR[GC_N]=${2:-$PWD}; GC_KNOWN[GC_N]=1; GC_GITDIR[GC_N]=''; GC_WT[GC_N]=''
  GC_ARGS[GC_N]=''; GC_HOOKSPATH[GC_N]=0; GC_VIA[GC_N]=''; GC_ENV[GC_N]=''
  GC_N=$((GC_N + 1))
}

# gc_sets_hookspath <i>: does the invocation set core.hooksPath for itself?
gc_sets_hookspath() { [ "${GC_HOOKSPATH[$1]}" = 1 ]; }

# gc_argv <i>: GC_ARGV=(the arguments after the subcommand).
gc_argv() {
  local s=${GC_ARGS[$1]}
  GC_ARGV=()
  while [ -n "$s" ]; do GC_ARGV+=("${s%%"$_GC_US"*}"); s=${s#*"$_GC_US"}; done
}

# gc_opts <i>: GC_OPTS=(the git options that select the invocation's repo).
gc_opts() {
  GC_OPTS=(-C "${GC_DIR[$1]}")
  if [ -n "${GC_GITDIR[$1]}" ]; then GC_OPTS+=("--git-dir=${GC_GITDIR[$1]}"); fi
  if [ -n "${GC_WT[$1]}" ]; then GC_OPTS+=("--work-tree=${GC_WT[$1]}"); fi
}

# gc_pending <i> [added]: the root-relative paths commit <i> takes beyond the current
# index. The gates run before the command, so `git add -A && git commit` would be judged
# on the index from before the add: this adds what each earlier `git add` / `git stage`
# for the same repo would stage (a `git add --dry-run` of its own arguments, in its own
# directory) and, for `commit -a`, the tracked changes. "added" leaves out deletions.
# The dry-runs use a scratch copy of the index: `add --dry-run` still takes index.lock,
# and the gates run in parallel (an IDE may hold it too). GIT_EDITOR=false: `add -e`
# would open an editor even in a dry-run.
# ranger: shortcut — `commit <pathspec>`/-i/-o, `git rm`/`mv` and a `reset` between the
# add and the commit are not modelled; the last one over-includes, the safe direction.
# Upgrade (model them) when such a command gets denied or asked in daily use.
gc_pending() {
  local i=$1 j gd keep='add|remove' idx
  [ "$2" = added ] && keep='add'
  gd=$(gc_git "$i" rev-parse --absolute-git-dir 2>/dev/null) || return 0
  idx=$(mktemp "${TMPDIR:-/tmp}/ranger-index.XXXXXX") || return 0
  cp "$gd/index" "$idx" 2>/dev/null || rm -f "$idx"   # no index yet: start from empty
  {
    export GIT_INDEX_FILE="$idx" GIT_EDITOR=false
    for ((j = 0; j < i; j++)); do
      case ${GC_SUB[j]} in add|stage) ;; *) continue ;; esac
      [ "$(gc_git "$j" rev-parse --absolute-git-dir 2>/dev/null)" = "$gd" ] || continue
      gc_argv "$j"
      gc_git "$j" add --dry-run "${GC_ARGV[@]}" 2>/dev/null
    done
    if gc_flag_all "$i" a --all; then gc_git "$i" add --dry-run -u 2>/dev/null; fi
  } | sed -nE "s/^($keep) '(.*)'\$/\\2/p" | sort -u
  rm -f "$idx"
}

# gc_git <i> <git args>...: run git against the invocation's repo.
gc_git() {
  gc_opts "$1"; shift
  git "${GC_OPTS[@]}" "$@"
}

# _gc_vals <subcommand>: the options of commit and push that take a value, from
# `git commit -h` and `git push -h` (git 2.56):
#   _GC_VS  letters whose value is the rest of the cluster or else the next word (-mfun, -m x)
#   _GC_VA  letters whose value is optional and only attached (-Sn, -uno): the rest of the cluster
#   _GC_VL  long options whose value is the next word unless given as --opt=value
# Never in _GC_VS or _GC_VL: an option whose value is optional or attached only (-S, -u,
# --force-with-lease, --signed, --recurse-submodules). Skipping a word git reads as a flag
# would hide that flag. A missing entry only makes a value read as a flag.
_gc_vals() {
  _GC_VS='' _GC_VA='' _GC_VL=''
  case $1 in
    commit) _GC_VS=mFCctU _GC_VA=Su
      _GC_VL='--message --file --reuse-message --reedit-message --template --author --date --fixup --squash --cleanup --trailer --pathspec-from-file --unified --inter-hunk-context' ;;
    push) _GC_VS=o _GC_VL='--push-option --repo --receive-pack --exec' ;;
  esac
}

# _gc_is_prefix <arg> <long option>...: is <arg> (a --word, at least one letter) a prefix
# of one of them? Git takes any unique prefix of a long option, and refuses an ambiguous one.
_gc_is_prefix() {
  local a=$1 l; shift
  [ "${#a}" -gt 2 ] || return 1
  for l in "$@"; do case $l in "$a"*) return 0 ;; esac; done
  return 1
}

# _gc_flag <stop> <i> <letter|''> [<long option>...]: is the flag among the arguments?
# The value of an option in _gc_vals is skipped, and a short cluster is read letter by
# letter up to the first letter that takes a value (-am x has -a, -mfun has none).
# stop=1: stops at `--` and matches a long option exactly or as --opt=…
# stop=0: reads every argument, `--` included, and also matches a prefix (--no-veri).
_gc_flag() {
  local stop=$1 s=$3 a l k c skip=0
  gc_argv "$2"; _gc_vals "${GC_SUB[$2]}"; shift 3
  for a in "${GC_ARGV[@]}"; do
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    case $a in
      --) [ "$stop" = 1 ] && return 1 ;;
      --*)
        for l in "$@"; do
          if [ "$a" = "$l" ] || [[ $a == "$l"=* ]]; then return 0; fi
          if [ "$stop" = 0 ] && _gc_is_prefix "${a%%=*}" "$l"; then return 0; fi
        done
        # shellcheck disable=SC2086  # the list is split into its words on purpose
        case $a in *=*) ;; *) _gc_is_prefix "$a" $_GC_VL && skip=1 ;; esac ;;
      -?*)
        for ((k = 1; k < ${#a}; k++)); do
          c=${a:k:1}
          if [ -n "$s" ] && [ "$c" = "$s" ]; then return 0; fi
          case $_GC_VA in *"$c"*) break ;; esac
          case $_GC_VS in *"$c"*) [ "$k" = $((${#a} - 1)) ] && skip=1; break ;; esac
        done ;;
    esac
  done
  return 1
}

# gc_flag <i> <letter|''> [<long option>...]: is the flag among the options before `--`?
# For a check where finding the flag relaxes the answer: its one use is the current-branch
# check of the security gate (no refspec, no --all, --branches, --mirror or --tags). git reads
# nothing after `--` as an option. It lifts no deny: --force-with-lease exempts nothing.
gc_flag() { _gc_flag 1 "$@"; }

# gc_flag_all <i> <letter|''> [<long option>...]: the same over every argument, `--`
# included, and a prefix of the long option counts. For a check where finding the flag
# makes the answer stricter (--no-verify asks, --force denies): `-m -- --no-verify` must
# not hide the flag, and a word read as a flag by mistake only adds an ask.
gc_flag_all() { _gc_flag 0 "$@"; }
