# Plan: The git gates read a git call behind a wrapper or an environment change

Status: approved
Spec: ./spec.md

## Files to change

- `claude/plugins/kitsune/scripts/_git-cmd.sh`: the parser. Two new arrays per call, the wrapper grammars, the unread rule, the environment tracking. Update the header comment (Understood, Not understood).
- `claude/plugins/kitsune/scripts/git-hooks-gate.sh`: two new asks in the `commit|push` branch, and the header comment.
- `claude/plugins/kitsune/scripts/security-gate.sh`: comment only. The loose matches no longer cover "what the parser does not follow (`xargs git branch -D`, `sudo git reset --hard`)". They cover quoted text. No logic change.
- `claude/plugins/kitsune/tests/git-gates.test.sh`: one new section of rows, right above the section `review marker belongs to the repo of the session that ran /code-review`. From that section on `$R` and `$S` count as reviewed, so a review deny row placed lower would fail. No existing row changes.
- `README.md`: the `security-gate` and `git-hooks-gate` rows of the hook table name the new asks in one clause each.
- `claude/plugins/kitsune/.claude-plugin/plugin.json`: version 4.8.0 becomes 4.8.1. `main` is at 4.8.0 since the terminal band merged, and this change is a patch step on top of it.

The native git hooks spec is no longer in the repo (it moved into the brain after its merge), so no older spec file is edited. The brain's notes are updated by the retro after this PR is merged, not by the build.

`commit-hygiene.sh`, `review-gate.sh` and `pre-commit-checks.sh` are not edited. They read the parser's arrays and so see the new calls.

## The parser change, exactly

All in `_git-cmd.sh`. bash 3.2: no namerefs, no associative arrays, helpers share state through the callers' locals, as the file does today.

**New state**

- `GC_VIA[i]`: the name of the unread command the call stands behind (the command word without its folder), or empty.
- `GC_ENV[i]`: the names changed in the call's environment that are not on the pass list, joined with `, `, each once, or empty. `env -i` is the entry `env -i`.
- `gc_parse` resets both arrays and calls `_gc_cmd "$1" "${2:-$PWD}" 0 1 '' ''`.
- `gc_via <i>` and `gc_env <i>`: predicates, true when the field is not empty, next to `gc_known`.
- `_GC_ENV_PASS`: the pass list of the spec as one string with a space before and after each name.
- `_gc_env_add <list> <name>`: sets `_GC_E` to the list plus the name, unless the name is on the pass list or already in the list. The pass list is checked against the name as given. The name is stored with every character outside `A-Za-z0-9._+-` turned into `?` (R38), except the fixed entry `env -i`.
- `_gc_unread` stores its name the same way: `${name//[^A-Za-z0-9._+-]/?}`. So `GC_VIA` and `GC_ENV` never hold a quote or a control character.
- `_gc_env_live <name>`: true for `HOME`, `PATH`, `XDG_CONFIG_HOME` and `GIT_*`.

**`_gc_cmd <string> <dir> <depth> [<known>] [<envc>] [<cvia>]`**

- New locals: `envc=${5-}` (names exported so far in this command string), `cvia=${6-}` (the unread command this whole string runs behind) and `allexp` (1 after `set -a`, starts as the caller's value or 0).
- `O(` and `O)` leave `envc` alone (R42). Only `dir` and `known` are on the stack, as today.
- An `S` token is parsed with `"$envc" "$cvia"` passed on. A prefix of the simple command does not reach its substitutions.
- On return it sets the global `_GC_ENVC=$envc`.

**`_gc_simple <word>...`** becomes a prefix loop plus `_gc_run`.

```bash
_gc_simple() {
  local envs=$envc via=$cvia c b re bare=''
  while [ $# -gt 0 ]; do
    re='^([A-Za-z_][A-Za-z0-9_]*)[+]?='
    if [[ $1 =~ $re ]]; then                     # NAME=value, NAME+=value: before the basename
      _gc_env_add "$envs" "${BASH_REMATCH[1]}"; envs=$_GC_E
      bare+="${BASH_REMATCH[1]} "; shift; continue
    fi
    c=${1##*[\\/]}
    case $c in
      '!'|'{'|'}'|if|then|else|elif|fi|do|done|while|until|coproc) shift ;;
      function) shift; [ $# -gt 0 ] && shift ;;
      exec|command|builtin|nohup|time) shift; while [[ $1 == -* ]]; do shift; done ;;
      env)       # -i - --ignore-environment, -u/--unset NAME (four spellings), -v -0 --debug --null,
                 # NAME=value. Any other option: read each later word that holds whitespace and
                 # the text git as a command string behind env, then _gc_unread env "$@"; return 0
      timeout|gtimeout)   # options of R2, then one duration word, else _gc_unread "$c" "$@"; return 0
      nice)               # options of R3, any other -word: _gc_unread nice "$@"; return 0
      *) break ;;
    esac
  done
  if [ $# -eq 0 ]; then                          # only assignments: R31, R33
    for b in $bare; do
      if [ "$allexp" = 1 ] || _gc_env_live "$b"; then _gc_env_add "$envc" "$b"; envc=$_GC_E; fi
    done
    return 0
  fi
  _gc_run "$@"
}
```

- `bare` is only used when no command word follows. With a command word the names are prefixes and are already in `envs`.
- After a wrapper the loop goes round again, so wrappers nest (R4) and `timeout 5 env HOME=/tmp git …` works (R23).
- In the `env` branch an entry for `-i`, `-` and `--ignore-environment` is `_gc_env_add "$envs" 'env -i'`.
- In the `env` branch, a word read as a command string first loses an attached option in front of it (R41): `--split-string=` is cut off, and from a word that starts with `-` the shortest leading part that ends in `S` is cut off (`${w#-*S}`), so `-Sgit commit -n` and `-iSgit commit -n` both leave `git commit -n`. The tokenizer hands `env -S'git commit -n'` over as the one word `-Sgit commit -n`.

As built after the first review round, the parser changed in these places. `_gc_cmd` is one scope: its parameter `inh` holds the changes of its caller, its local `envc` its own, and when the scope ends `envc` is appended to every call recorded since the scope began, so a change counts before and after the call (R29). Assignments that stand alone and are not counted go into a `bare` list, added at the end when the scope has `set -a`. `eval` returns its `envc`, `bare`, `set -a` and `set -k` to its caller, a `$( … )` returns only `bare`, a shell nothing. `_gc_unread` keeps its words in an array and empties `"$@"`, because bash copies `"$@"` on every function call and walks a slice from the start. Each git call takes the words up to the next `git` (R43), a shell the words `_gc_shell_words` counts. `_gc_names` reads a word as a change of a counted name (R48). `_gc_env_split` cuts the `-S` option off and runs `_gc_simple env` on the split words plus the words after them, one level deeper (R44), and `_gc_unread` does the same for its first word `env`. The wrappers have named option lists (R45, R46), the `set` branch reads `-o NAME` at the end of a cluster and `-k` (R33, R50), `_gc_shell` reads options with values, `-s`, `-a` and `-k` (R51, R53), `_gc_is_git` and `_gc_is_shell` match any letter case (R52), `_gc_has_git` decides whether a string is parsed and finds `"g"it` and `$'…'` (R56), and the tokenizer decodes `$'…'` with `printf -v`. Past depth 8, `GC_DEEP=1` makes the git-hooks gate ask (R54). `_gc_env_add` no longer drops a repeated name, the gate shows each name once. A prefix on a call of a function the command defines is applied to every call at the end of `gc_parse` (R57).

As built after the second review round, seven checks changed shape. A work budget `_GC_BUDGET` (40,000, set in `gc_parse`) is charged by the tokenizer per step (1 and the string's length divided by 8,192, a heredoc 200), by `_gc_cmd` per token and per call its changes reach (times the list's length), by `_gc_simple` per round, by `_gc_unread` per word and per call, and by the loops of `_gc_brace`, `_gc_ansi` and `_gc_names`. Spent, it sets `GC_DEEP` (R58). `_gc_simple` hands an unread `env` to `_gc_unread env`, which reads the `-S` string once. `_gc_is` is the one place that decides whether a command word is git, a shell or env: `=`, folder (`_gc_base`, which reads the last 512 characters) and `.exe` are cut and the rest is matched as a glob pattern with `nocasematch` (R59). The tokenizer expands an unquoted word with a brace list through `_gc_brace` (R60) and decodes `\u`, `\U` and `\c` in `$'…'` through `_gc_ansi` before `printf %b` (R56). `_gc_env_split` turns backslash pairs into spaces (R61). allexport is found by `_gc_allexport` over every word of a scope and by option clusters of `set`, `setopt`, `unsetopt` and the shells, and adds the entry `set -a` to every call in the scope. The `bare` list is gone (R33, R50, R51). `_gc_envcmd` counts an argument with no readable name, and takes `integer`, `float`, `setopt` and `unsetopt` (R27, R62). `_gc_names` reads each name that stands on its own in a word through `_gc_tr f` and a split into fields, and the standalone `path=` is PATH (R48, R63). `_gc_simple` records a prefix for every command word before `_gc_run` (R57). `_gc_unread` records, for each git word whose next words hold a subcommand, a call with every word after it (R64). `_gc_run` no longer scans a shell's or eval's words, and reads only `-v` of `printf` (R65). Every `${x//…/…}` on text from the command goes through `_gc_tr`, which reads 4,096-character chunks in 128-character windows, since bash 3.2 takes cubic time for it on a long string. `_gc_has_git` also passes a string with a glob or brace character or `$'`.

As built after the third review round, the fixes are kept to what the review listed. `_gc_base` finds the last `/` or `\` in 512-character windows read backwards from the end, and no longer sets `GC_DEEP` (R59). `GC_DEEP` is a bit set: 1 for the depth limit, 2 for a spent budget or a brace word over 256 expansions, and the git-hooks gate names the length first and the nesting only for bit 1 (R54, R58). A brace word over 256 expansions sets it only when `_gc_spells` finds the letters of git, sh or env or a glob character in it, and an empty brace result is dropped (R60). The tokenizer reads `$"` as `"` (R66) and keeps a `(` attached to word text in the word up to its matching `)`. `_gc_is` answers yes for a word that holds `(` or `)` and no whitespace, `_gc_simple` sends such a command word to `_gc_run`, which reads it as git, and `_gc_has_git` passes a string with `(` (R67). The tokenizer emits an `X` token with the text of each `$((`, `$[` and `${` (`_gc_close` finds the end of the last two), and `_gc_cmd` hands it to `_gc_xscan` in the current scope (R68). An option word with `$` or a backtick turns allexport on in `_gc_envcmd`, `_gc_shell` and the `shopt` branch, and makes `env` unread in `_gc_simple`, where `_gc_env_split` then reads a later word with the text git as the command string (R69). The allexport scan left `_gc_cmd`'s token loop: `_gc_ax` reads the word of each round of `_gc_simple`, the arguments of the commands `_gc_run` reads itself and the words of an unread command before its first git word, and skips a word with whitespace (R70). `_gc_names` skips a word with whitespace unless it starts with an assignment, and `_gc_envcmd` still reads every argument of an export command (R71).

As built after the fourth review round, Max approved one more round for a fixed list. `_gc_has_git` passes a string with `$"` (R66). In the tokenizer a `(` after `if`, `then`, `else`, `elif`, `do`, `while`, `until`, `time`, `{` or `!` is an operator again, and `_gc_simple` runs `_gc_names` on a command word that holds `(` or `)` before `_gc_run` reads it as git (R72). `_gc_capture` counts its nesting in `_GC_NEST` and past 64 levels reads no further, setting bit 1 of `GC_DEEP` when the rest holds the text git (R73). The tokenizer stops at `_GC_RESERVE` (10,000 units) instead of 0, and sets bit 2 only when `_gc_has_git` holds for the cut word and the rest. The parse of the words it read runs on the reserve, and every other budget check sets bit 2 at 0 as before (R74). The comment on the budget in `gc_parse` now says what holds after the fix. No gate script changed.

As built after the fifth review round, Max approved one more round for a fixed list. The tokenizer keeps `lo`, the start of the open command: `_gc_op` moves it at the level that emits tokens, and `_gc_capture` hands it to the scan inside `$( … )`. At the reserve `_gc_has_git` reads the text from `lo` to the end, so a call whose `git` word was read and whose flags were not still asks (R74). The words after which an attached `(` is an operator are the full reserved word lists of bash and zsh and zsh's precommand modifiers, matched exactly (R72). `_gc_tr q` also takes `$` out, and `_gc_has_git` no longer matches `$"` as text, so `g\$\"i\"t` in a double-quoted `bash -c` string is parsed (R66, R75). `_gc_ansi` turns `\'`, `\"` and `\?` into the plain character before `printf %b`, and the tokenizer sends a `$'…'` with one of them to it (R56). `rg -t sh -c '…'` keeps its decision, recorded as a cost. No gate script changed.

As built after the sixth review round, Max approved one more round for a fixed list. `_gc_close` gives one past the end when no bracket closes, so the length `_gc_sub` cuts for an unclosed `${` or `$[` is never negative and the parse goes on (R77). Every other substring of the parser was probed with unclosed input (`$(`, `$((`, a backtick, `<(`, both quotes, `$'`, a heredoc with no end, a trailing backslash) and none printed to stderr. The `printf %b` of a `$'…'` drops its warning for a `\x` with no digit. `gc_cut_commit`, new in the shared parser file, adds a commit with no arguments in the session's directory when bit 2 of `GC_DEEP` is set and the command text holds `commit`. The review gate, commit hygiene and the pre-commit checks call it after `gc_parse`, so they fail closed for a commit the budget cut off (R78 to R80). The security gate and the git-hooks gate do not call it.

As built after the seventh review round, Max approved one more round for a fixed list. In the tokenizer, the double quote loop charges 1 and the length divided by 16,384 per step and stops at the reserve, the backtick loop jumps from one backtick or backslash to the next in 512-character windows (`_gc_upto`), a step each, and stops at the reserve, and the heredoc loop stops at the reserve. The loop of `_gc_tok` then reads the rest as R74 says, and `_gc_sub` copies the rest of the string for an unclosed `$[` or `${` at most once past the reserve, since both of its callers stop there (R81). `gc_cut_commit` also reads the command through `_gc_tr q` when the plain text holds no `commit` (R82). `_gc_run` reads a command word with a group that it takes as git a second time through `_gc_unread` when the next word is a git word (R83), and returns early for `export`, `declare`, `typeset`, `readonly` and `local` whose only option is `-p` with no `=`, `$` or backtick in a word (R84). A brace word past 256 steps sets bit 4 of `GC_DEEP`, which `gc_cut_commit` does not read and the git-hooks gate reads like bit 2. The git-hooks gate's reason for a spent budget no longer claims git text in the part not read (R85).

As built after the eighth review round, Max approved one more round, for texts only. No script changed except one comment in `_git-cmd.sh`, and no gate decision changed. R84, that comment and the Review 7 row on `-p` now say that `-p` gives a variable no value, that bash's `export -p NAME` still exports NAME, that `export -p GIT_DIR; git commit -m x` gets no decision as on `main`, and that R86, below, covers such a command with an assignment in front of the command word. The Review 7 row on bit 4 says the git-hooks gate asks for a brace word over the limit only when the word may spell git, a shell or env, or holds a glob character. The sentence on quoted text in the README and the spec adds `$( )` and backticks inside double quotes. Three rows were added to `tests/git-gates.test.sh`: `export -p GIT_DIR; git commit -m x` gets no decision, `bash -c 'GIT_DIR=/g; export -p GIT_DIR; git commit -m x'` asks, and `git {x1,…,x258,commit} -m x` gets no decision.

As built after the ninth review round, Max approved one more round. In `_gc_run` the early return for an export command with only `-p` also needs `pre` empty, the names `_gc_simple` read in front of the command word, so `GIT_DIR=/g export -p GIT_DIR; git commit -m x` takes the path it took before round 7 and asks (R86). Test rows in `tests/git-gates.test.sh` next to the R84 rows: that command, `HOME=/tmp export -p HOME; git commit -m x` and the `bash -c` form ask at the git-hooks gate. The texts of R84, the comment in `_git-cmd.sh` and the Review 7 row on `-p` say that the names after `-p` are read as before R84 when an assignment stands in front, and that a name set through `printf -v "$x"` or a sourced file passes as on `main`. The comment at `git-hooks-gate.sh` for a spent budget names the exception of R74. One row pins that `case` arms named `PATH` and `HOME` ask (Review 9 ruling).

As built after the tenth review round, Max approved one more round, for texts only. No gate decision changed, and the only script edit is the comment in `_git-cmd.sh`. R84, R86, that comment, the Review 7 and Review 9 rows, the constraint row on speed (now in the terms of R75) and the size of the parser were reworded to what the code does and what probes show. Three rows were added to `tests/git-gates.test.sh`: `GIT_DIR=/g export -p; git commit -m x` gets no decision, `GIT_DIR=/g export -p FOO; git commit -m x` asks with FOO, and `f() { local -; set -e; git commit -m x; }; f` asks. Rulings rows name posix mode and `local -`.

As built after the eleventh review round, Max approved one more round, for texts only. No gate decision changed and no test row was added. The only script edit is one word in the comment above `_gc_unread` in `_git-cmd.sh`. The spec's constraint row on speed lost two clauses and names a follow-up, the spec's line on the parser's size lost its quoted output, and the Review 10 row on `local -` was corrected. Two lines of this plan on `_gc_unread` say "directly". A rulings row names the ask for `[ ${#HOME} -gt 0 ] && git commit -m x` as a cost.

As built after the twelfth review round, Max approved one more round and chose to fix the security gate's time in code. The security gate's loop over the parts of a command, the container checks, skips a part that holds neither `cd` nor `docker`, one line in `security-gate.sh` (R87). The loop starts several processes for each part it reads, on `main` too, so a command of over 1,400 parts took over 9 seconds on both trees. `main` decided the command of R76 in under a second only because it denied the force push before the loop. Three timed rows were added to `tests/git-gates.test.sh`. The spec's constraint row on speed names R87 in place of the follow-up, the risk line of this plan says R40 measures two shapes and lost a time the twelfth review could not reproduce, and the spec's line on the parser's size says "about 55".

As built after the thirteenth review round, Max approved one more round, for texts only. No gate script changed, and the only edit to the test file is one comment. The paragraph above and the first Review 12 row say "over 1,400 parts", and the acceptance line on measured times gives R73 its bound of 5 seconds.

As built after the fourteenth review round, Max approved one more round. In `_git-cmd.sh` four checks stop at the reserve in place of a budget of 0. They are the `$'…'` loop and the group loop in `_gc_tok`, `_gc_ansi`, and `_gc_brace`. The `$'…'` loop, the group loop and `_gc_ansi` leave the rest to the tokenizer's loop, which stops. `_gc_brace` stops at the reserve when it starts above it. It keeps the check at 0 when it starts at or under the reserve, as for the last word after the tokenizer stopped. Six rows labelled R88 were added to `tests/git-gates.test.sh`. Five are at the security gate and are denied: `git push --force origin x; echo` followed by a `$'…'` of 30,000 characters `a`, a `$'…'` of 16,000 escapes `\x61`, a `$'…'` of 2,000 escapes `\u0061`, a word `x(…)` of 30,000 characters `a` or a brace list of 9,000 words. One is at the git-hooks gate, for the `$'…'` of 30,000 characters, and asks. R88 was added to the spec, and two rows were added to the rulings. The fifteenth round reverted the four checks in `_git-cmd.sh`, and the five rows at the security gate now pass through the text match of R89, and the row at the git-hooks gate asks because the budget is spent.

As built after the fifteenth review round, Max approved one more round and decided that a command whose budget ran out is denied by the security gate when its text holds a force push. `_git-cmd.sh` is back at its state after the thirteenth round, except in `_gc_is`, which cuts a leading `=` and a trailing `.exe` by offset: both pattern removals took time that grows with the square of the word's length on bash 3.2. `security-gate.sh` has one new block after the push loop. When bit 2 of `GC_DEEP` is set, it joins each line that ends in a backslash to the next with one `sed`, splits the text with one `tr` at `;`, `&`, `|` and line breaks and runs one `grep -E` on the parts for the word `git` (also after a `/` and with `.exe`), later the word `push`, and after it `--force`, a short cluster with `f`, `--mirror` or a word that starts with `+` (R89). The R88 row for the brace list now builds 9,000 words. The R87 row for the command of R76, the R74 row for the same command and the R80 row expect a deny at the security gate. New rows in `tests/git-gates.test.sh`: 20 rows labelled R89, each at the security gate and the git-hooks gate, three labelled R74 for long words without git that get no decision again, and two timed rows labelled R90 for a `python3 -c` of 600 KB and a force push.

As built after the sixteenth review round, Max approved one more round. The text match of R89 also ends a word at `<` and `>`. One `awk` pass joins a line that ends in a backslash to the next, in place of the `sed` loop. Measured with the macOS awk, 594,000 bytes in 66,000 continued lines take 0.049 seconds (the `sed` loop 0.78), 300,000 lines that hold only a backslash 0.095 seconds (the `sed` loop 2.0) and the command of R90 0.018 seconds. In a Debian container, the 66,000 continued lines take 0.009 seconds with mawk 1.3.4 and 0.015 with GNU awk 5.2.1, where GNU sed 4.9 took 16.6, and the 300,000 backslash lines 0.020 and 0.047, where GNU sed took 42.9. The README's row on the security gate names the deny and the way around it, a script file. `tests/git-gates.test.sh` has 25 rows labelled R89, each at the security gate and the git-hooks gate.

As built after the seventeenth review round, which Max made the last. `_gc_end` tests a word for a brace list with the regex `[{].*[,.].*[}]` after the check that it holds an unquoted `{`, in place of the glob `1*{*[,.]*}*`. On `/bin/bash` the regex took under 0.03 seconds on words of 10 KB, 100 KB and 600 KB, and the glob 14 seconds on a word of 10 KB. The command of R91 with 3,500 copies of `{a,` now takes 0.10 seconds at the security gate and 0.17 at the git-hooks gate, with 35,000 copies 0.19 and 0.29, where the old test took 16 to 26 seconds at each gate and `main` takes 0.08 and 0.14 seconds and 0.15 and 0.21. No other pattern was slow: every other pattern of `_git-cmd.sh` with three `*` took about 0.01 seconds on a crafted 10 KB input. The text match of R89 reads `>&`, `<&` and `&>` as a space, with one `sed` before the `awk` pass. The README's row on the security gate says the deny holds for the spellings the spec names and any other spelling is asked. `tests/git-gates.test.sh` has 33 rows labelled R89 and four timed rows labelled R91.

As built, the sketch's comments are small functions: `_gc_timeout` and `_gc_nice` check a wrapper's grammar and set `_GC_K` to the words it takes, `_gc_env_split` reads the command strings behind an unread `env`, and `_gc_envs_add` adds a name to `envs`. The three regexes with `( )` or `|` are constants (`_GC_ASSIGN`, `_GC_DURATION`, `_GC_NICENESS`), since bash 3.2 reads them reliably only from a variable. `set -a` travels as a seventh `_gc_cmd` parameter.

**`_gc_run <command word> <arg>...`** dispatches on the command word without its folder.

| Command word | What happens |
|---|---|
| `cd`, `pushd` | as today |
| `git`, `git.exe` | `_gc_git "$@"` |
| `bash`, `sh`, `zsh`, `dash`, `ksh` | `_gc_shell "$@"`: today's shell branch as a function, nested `_gc_cmd` calls pass `"$envs" "$via"` |
| `eval` | `_gc_cmd "$*" "$dir" $((depth + 1)) "$known" "$envs" "$via"`, then `envc=$_GC_ENVC` (R34) |
| `echo`, `printf`, `for`, `select`, `case` | nothing (R15) |
| `export`, `declare`, `typeset`, `readonly`, `local`, `unset`, `set` | `_gc_envcmd "$cmd" "$@"` |
| anything else | `_gc_unread "$cmd" "$@"` |

**`_gc_unread <name> <word>...`**: sets `via` to the caller's `via` when that is set, else to `<name>`, as a local. Then one loop over the words. A word whose last path part is `git` or `git.exe`: `_gc_git` with the words after it. A shell name: `_gc_shell` with the words after it. The loop goes on to the next word in both cases, so every `git` word starts a call (R12). It never calls `_gc_unread` or `_gc_run` directly.

**`_gc_envcmd <command> <arg>...`**

- `set`: `-o allexport`, or a word of `-` and letters only that holds `a`, sets `allexp=1`. `--` ends the options.
- `export`, `declare`, `typeset`, `readonly`, `local`: `export` always exports. The others export when an option word holds `x`. For each argument that is not an option, the name is the part before `=` without a trailing `+`, and must be a valid name. It is added to `envc` when the command exports, or `allexp` is 1, or `_gc_env_live` holds.
- `unset`: each argument that is not an option is added to `envc` when `_gc_env_live` holds.

**`_gc_git`** stores `GC_VIA[GC_N]=$via` and `GC_ENV[GC_N]=$envs` next to the other fields. Nothing else in it changes.

## The gate change, exactly

In `git-hooks-gate.sh`, in the second `case`, branch `commit|push`, before the `gc_known` check:

```bash
if gc_via "$i"; then
  ask "this git ${GC_SUB[i]} runs behind ${GC_VIA[i]}, which the gates do not read through, so its repo, its arguments and its environment are not known and the gate cannot tell whether the kitsune git hooks (secret scan, push check) run for it. Confirm?"
  continue
fi
if gc_env "$i"; then
  ask "this git ${GC_SUB[i]} runs with ${GC_ENV[i]} set or changed in its environment, which can change the config, the repo or the hooks git uses, so the gate cannot tell whether the kitsune git hooks (secret scan, push check) run for it. Confirm?"
  continue
fi
```

Both use `ask`, the weaker kind, so `ask_strong` replaces them (R36). `jq --arg` already escapes the text (R38).

## Order

1. Parser state and plumbing: the two arrays, `gc_via`, `gc_env`, the new `_gc_cmd` parameters, `_gc_git` stores the fields, `_gc_run` and `_gc_shell` split out of `_gc_simple` with no change of behaviour.
   - Consumes: nothing.
   - Produces: `GC_VIA`, `GC_ENV`, `gc_via`, `gc_env`, `_gc_run`, `_gc_shell`. `bash claude/plugins/kitsune/tests/git-gates.test.sh` passes with the same count as before.
2. Wrappers read exactly: `timeout`, `gtimeout`, `nice`, `coproc`, `function`, the wrapper by path. Rows for R1 to R6 first, then the code.
   - Consumes: the prefix loop of step 1.
   - Produces: R1 to R6 green.
3. Unread commands: `_gc_unread`, the data commands, the fall-back of `timeout`, `nice` and `env`, the gate's first ask. Rows for R7 to R18, R38 first.
   - Consumes: `_gc_run`, `GC_VIA`.
   - Produces: R7 to R18 and R38 green.
4. Environment changes: `_GC_ENV_PASS`, `_gc_env_add`, `_gc_env_live`, the `env` grammar, the prefix names, `_gc_envcmd`, `_GC_ENVC`, the gate's second ask. Rows for R19 to R37 and R42 first.
   - Consumes: `GC_ENV`, the prefix loop.
   - Produces: R19 to R37 green.
5. R40's timing row, the header comments, the security gate's comment, the README rows, the version.
   - Consumes: everything above.
   - Produces: `bash test.sh` exit 0.

## Tests

All in `tests/git-gates.test.sh`, with the helpers that exist: `expect <label> <cwd> <command> <five decisions>` in the order security gate, git-hooks gate, hygiene, review gate, lint and tests gate, `-` to skip one. `gate_reason <cwd> <command>` and `reason_holds <label> <reason> <text>` for the reasons. `$S` is the session repo on a feature branch with the hooks in effect and nothing staged. `$R` has unreviewed code and junk staged, so `r_commit` expects `allow allow ask deny` and the lint column.

- R1, R2: `timeout 60 git commit --no-verify -m x` asks at the git-hooks gate and the reason holds `--no-verify`. `timeout 60 git commit -m x` in `$S` is `allow` in all five columns. `timeout -k 5 -s KILL 60 git push --force` and `timeout --kill-after=5 --signal=TERM --preserve-status -v 1.5m git push --force` are denied. `timeout -k5 -sKILL 90s git commit -n -m x` asks. `r_commit` with `timeout 60 git -C '$R' commit -m x` from `$S`.
- R3: `nice`, `nice -n 10`, `nice -n10`, `nice --adjustment 5`, `nice --adjustment=5` and `nice -10` in front of `git commit -n -m x` ask with the `--no-verify` reason. `nice git commit -m x` is `allow` in all columns. `r_commit` with `nice -n 10 git -C '$R' commit -m x`.
- R4, R5, R6: the rows named in the spec, and `coproc git commit -n -m x` and `function f { git commit -n -m x; }` ask with the `--no-verify` reason. `gate_reason` of `coproc git commit -m x` is empty.
- R7, R8: `timeout --weird 60 git commit -m x`, `timeout git commit -m x`, `nice --weird git commit -m x`, `env -C /tmp git commit -m x`, `env -P /x git commit -m x` and `env --chdir=/tmp git commit -m x` ask, and the reason holds `behind timeout`, `behind nice` or `behind env`.
- R9, R10: one row per form named in R9 with `git commit -m x` in `$S`, column two `ask`, and the reason holds `behind <name>` (`sudo`, `xargs`, `find`, `docker`, `ssh`, `stdbuf`, `caffeinate`, `doas`, `noglob`). The same for `git push` behind `sudo` and `xargs`.
- R11: the three deny rows of the spec, `echo x | xargs -n1 git push --force` denied, `stdbuf -oL git commit --no-verify -m x` with the `--no-verify` reason, and `sudo git -C '$R' commit -m x` from `$S` as `allow ask ask deny allow`.
- R12, R13: the rows of the spec, and a heredoc row `sudo bash <<'EOF'` with `git -C '$R' push --force` in the body, denied. The reason of `xargs sh -c 'git commit -m x'` holds `behind xargs`.
- R14: `sudo git status`, `xargs git add`, `sudo git log --oneline`, `brew install git` and `which git` are `allow` in all five columns.
- R15, R16: the rows of the spec, `allow` in the first two columns.
- R17: `git grep git push --force` run from `$S` is `allow` at the security gate. A second call read from the arguments would be a force push and be denied.
- R18, R41: the rows of the spec, the `--no-verify` ones with the `--no-verify` reason.
- R19, R20: one ask row per name in R19 with `git commit -m x`, the reason holds the name. `GIT_CONFIG_GLOBAL=/dev/null git push origin main` from `$R` asks. `FOO=1 FOO=2 BAR=3 git commit -m x` gives a reason that holds `FOO, BAR set or changed`.
- R21: a loop over the pass list written out in the test file, one row per name: `<NAME>=x git commit -m x` is `allow` at the git-hooks gate. One row with two names at once in all five columns.
- R22 to R26: the rows of the spec. The reason of `env -i git commit -m x` holds `env -i`.
- R27 to R30, R42: the rows of the spec, with `;` and with `&&`. For R42 also `(export FOO=1; case $x in a) git commit -m x ;; esac)` asks.
- R31, R32: the rows of the spec, and `GIT_DIR=/x; git commit -m x` and `PATH=/x:$PATH; git push` ask.
- R33, R34, R35: the rows of the spec, and `set -o allexport; FOO=1; git commit -m x` asks.
- R36, R37: `gate_reason` of the two commands of R36 holds `--no-verify`. `sudo git commit -m x && git push --no-verify` holds `--no-verify`. `FOO=1 sudo git commit -m x` holds `behind sudo`.
- R38: a command whose first word is a single-quoted name with a double quote and a real tab in it (the test puts the tab character into the command string, since the tokenizer keeps `$'\t'` as two characters) in front of `git commit -m x`: `decide` returns `ask`, not `badjson`, and the reason holds `behind we?ird?cmd`. A second row with `env -u 'a"b' git commit -m x`: the reason holds `a?b`.
- R39: the existing rows. No existing row is edited.
- R40: build a command of 2,000 words behind an unread command (`true w w w …`, so the unread scan runs) followed by `&& git commit -m x`, take `SECONDS` before and after one `decide git-hooks-gate`, pass when the difference is at most 2.

Before finishing, run the mutation check of `references/writing-good-tests.md` on the parser: drop the `timeout` branch, drop `_gc_unread`'s shell case, make `_gc_env_add` ignore the pass list, pass `$envs` in place of `$envc` to a substitution's parse, drop the duration check, drop the attached `-S` cut. Each must fail at least one row.

## Review focus

- A word that is `git` only after quote removal. The tokenizer removes quotes before the words reach `_gc_simple`, so `sudo "git" commit -n` and `sudo \git commit -n` must ask.
- `local via=${via:-$1}` style lines. In bash 3.2 check that the value comes from the caller's variable, or use a second variable.
- An empty `GC_VIA` or `GC_ENV` entry in bash 3.2 arrays: assign the field for every call, also when it is empty, so the indices stay in step with `GC_SUB`.
- The names in a reason come from the command. They are stored with every character outside `A-Za-z0-9._+-` as `?` (R38), and reach JSON only through `jq --arg`.
- The existing row `inline RANGER_SKIP_REVIEW=1 ignored` skips the git-hooks column. With this change that command asks there. The row stays as it is.

## Risks

- A daily command that holds a bare `git` word after another command starts to ask. Mitigation: only commit and push ask, quoted text is data, R14 to R17 pin the common shapes, R39 pins every old row.
- A grammar reads a wrapper's option value as the command. Mitigation: outside the named grammar the wrapper is unread, which asks.
- The parser gets slower on long commands. Mitigation: `_gc_unread` never calls itself directly, and R40 measures two shapes at the git-hooks gate.
