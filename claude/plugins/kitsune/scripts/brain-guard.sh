#!/bin/bash
# PreToolUse brain guard (R5, R6), wired for Bash, the plugin's brain MCP tools
# (mcp__plugin_kitsune_brain__*) and Write|Edit|MultiEdit. Prints a deny with its reason,
# nothing otherwise, and always exits 0. Runs before the brain project is registered too.
#   - A recursive or folder-wide Basic Memory delete is denied for everyone.
#   - A subagent (input has agent_id) may write, edit, move or delete only notes named by
#     their path in a writable space (BRAIN_WRITABLE): never decisions/, never a title.
#   - Write and Edit tool calls into the brain folder are denied outside its shape
#     (schema/ and README.md): notes go through bm tool write and bm tool edit.
source "${BASH_SOURCE[0]%/*}/_ran.sh" 2>/dev/null
source "$(dirname "$0")/_brain.sh"
INPUT=$(cat)
brain_init "$INPUT" guard

deny() {
  jq -nc --arg r "Brain guard: $1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$r}}'
  exit 0
}
DECISIONS="Max's decisions live in decisions/, and a subagent may not write, edit, move or delete them. Report the change you would make to the main session instead."
RECURSIVE="a recursive or folder-wide Basic Memory delete is denied for everyone. Delete one note at a time with bm tool delete --identifier <path> --project brain."
# The writable spaces as an alternation (me|projects|...). Empty means nothing is writable.
ALT=${BRAIN_WRITABLE// /|}

{ IFS= read -r TOOL; IFS= read -r AGENT; } < <(printf '%s' "$INPUT" | jq -r '(.tool_name // ""), (.agent_id // "")' 2>/dev/null | tr -d '\r')

case $TOOL in
  Bash)
    CMD=$(printf '%s' "$INPUT" | jq -r '.tool_input.command // ""' 2>/dev/null)
    # Quotes and backslashes removed: dec""isions, "delete" and b\m read as the shell reads them.
    STRIPPED=$(printf '%s' "$CMD" | tr -d "\"'\\\\")
    BM='(^|[^[:alnum:]_.-])(bm|basic-memory)(\.sh)?[[:space:]]+tool[[:space:]]+'
    # bm or basic-memory as a word anywhere, also as the value of an assignment (B=bm).
    # Case-insensitive: APFS ignores case, so BM runs bm.
    MENTION=""
    printf '%s' "$STRIPPED" | grep -qiE '(^|[^[:alnum:]_.-])(bm|basic-memory)(\.sh)?([^[:alnum:]_-]|$)' && MENTION=1
    if printf '%s' "$STRIPPED" | grep -qiE "${BM}delete" && printf '%s' "$STRIPPED" | grep -qiE -- '--recursive|--path'; then
      deny "$RECURSIVE"
    fi
    # The tokenizer: every bm call in the command, also inside ( ), $( ), backticks, a
    # double-quoted $( ), bash -c and eval. A call is any word followed by `tool` and
    # write|edit|move|delete (so an alias, a function or $B counts), or bm followed by an
    # expansion in those places. Prints recursive (a folder-wide delete), deny (a target
    # that is not a note path in a writable space), ok (every call is fine) or none.
    VERDICT=$(printf '%s' "$CMD" | BM_MENTIONED=$MENTION BM_SPACES="$BRAIN_WRITABLE" perl -e '
      my $cmd = do { local $/; <STDIN> };
      my @sp = split " ", ($ENV{BM_SPACES} // "");
      my $alt = join "|", map { quotemeta } @sp;
      my $ok = @sp ? qr{^(?:$alt)/[^/]} : qr{(?!)};
      my $okdir = @sp ? qr{^(?:$alt)(?:/|$)} : qr{(?!)};
      my $mention = $ENV{BM_MENTIONED} ? 1 : 0;
      my %flag = map { $_ => 1 } qw(--overwrite --json --local --cloud --recursive --replace-subsections --no-replace-subsections --help);
      my %target = map { $_ => 1 } qw(--identifier --path --destination --directory);
      my %verb = map { $_ => 1 } qw(write edit move delete);
      my %esc = (n => "\n", t => "\t", r => "\r", a => "\a", b => "\b", e => "\e", f => "\f", v => "\x0b");
      sub norm { my $v = lc shift; $v =~ s{^memory://}{}; $v =~ s{^brain/}{}; return $v }
      sub good { my ($v, $re) = @_; $v = norm($v); return 0 if $v =~ m{(?:^|/)\.\.(?:/|$)}; return $v =~ $re ? 1 : 0 }
      sub val { (my $v = $_[0]{v}) =~ s/^\$+//; return lc $v }   # a leading $ is stripped
      sub isbm { return val($_[0]) =~ m{(?:^|/)(?:bm|basic-memory)(?:\.sh)?$} }
      sub ansi { my $s = shift; $s =~ s{\\(x[0-9a-fA-F]{1,2}|u[0-9a-fA-F]{1,4}|U[0-9a-fA-F]{1,8}|[0-7]{1,3}|.)}{
        my $e = $1; $e =~ /^[xuU](.+)/ ? chr(hex $1) : $e =~ /^[0-7]+$/ ? chr(oct $e) : exists $esc{$e} ? $esc{$e} : $e }ge; return $s }
      sub segments { # words with quotes and escapes resolved. ; | & ( ) ` and newlines end a segment.
        my @c = split //, shift;
        my @segs = ([]); my ($w, $has, $x, $q) = ("", 0, 0, "");
        my $end = sub { push @{$segs[-1]}, { v => $w, x => $x } if $has || length $w; ($w, $has, $x) = ("", 0, 0) };
        for (my $k = 0; $k <= $#c; $k++) {
          my $c = $c[$k];
          if ($q eq "\x27") { if ($c eq $q) { $q = "" } else { $w .= $c } next }
          if ($q eq "\"") {
            if ($c eq "\"") { $q = ""; next }
            if ($c eq "\\" && $k < $#c && $c[$k + 1] =~ /[\$`"\\\n]/) { $w .= $c[++$k]; next }
            $x = 1 if $c eq "`" || $c eq "\$";
            $w .= $c; next }
          if ($c eq "\\") { $w .= $c[++$k] if $k < $#c; $has = 1; next }
          if ($c eq "\$" && $k < $#c && $c[$k + 1] eq "\x27") { # $"\x27...\x27": ANSI-C quoting
            my $j = $k + 2; my $s = "";
            while ($j <= $#c && $c[$j] ne "\x27") { if ($c[$j] eq "\\" && $j < $#c) { $s .= $c[$j] . $c[$j + 1]; $j += 2 } else { $s .= $c[$j++] } }
            $w .= ansi($s); $has = 1; $k = $j; next }
          if ($c eq "\"" || $c eq "\x27") { $q = $c; $has = 1; next }
          # 2>&1, >&2 and &> are redirections, not a background &.
          if ($c eq "&" && (($w =~ /[<>]$/) || ($k < $#c && $c[$k + 1] eq ">"))) { $w .= $c; next }
          if ($c =~ /[\s;|&()`]/) { $end->(); push @segs, [] if $c !~ /[ \t]/ && @{$segs[-1]}; next }
          $x = 1 if $c eq "\$";
          $w .= $c }
        $end->();
        return grep { @$_ } @segs }
      my ($found, $bad, $rec, $n) = (0, 0, 0, 0); my @todo = ($cmd);
      while (defined(my $text = shift @todo)) {
        last if ++$n > 200;
        for my $seg (segments($text)) {
          for my $i (0 .. $#$seg) {
            my $t = $seg->[$i];
            push @todo, $t->{v} if $t->{v} =~ /\$\(|`/;   # a command substitution inside double quotes
            push @todo, $seg->[$i + 1]{v} if defined $seg->[$i + 1] && val($t) =~ /^(?:-c|eval)$/ && $seg->[$i + 1]{v} =~ /\s/;
            next unless defined $seg->[$i + 2];
            my ($t1, $t2) = ($seg->[$i + 1], $seg->[$i + 2]);
            my $tool = val($t1) eq "tool";
            next unless ($tool || $t1->{x}) && ($verb{val($t2)} || $t2->{x});
            next unless isbm($t) || $tool || ($t->{x} && $mention);
            $found++; my @t; my $j = $i + 3; my $help = 0;
            my $del = val($t2) eq "delete" || $t2->{x};
            while ($j <= $#$seg) {
              my $a = $seg->[$j++]{v};
              if ($a =~ /^(?:\d+|&)?(?:>>?|<<?<?|>&|<&|>\|)(.*)$/s) { $j++ if $1 eq ""; next }   # a redirection and its file
              if ($a =~ /^(--[a-z-]+)=(.*)$/s) { my $k = lc $1; $rec = 1 if $del && $k =~ /^--(?:path|recursive)$/; push @t, [$2, $k eq "--directory" ? $okdir : $ok] if $target{$k}; next }
              if ($a =~ /^--/) {
                my $k = lc $a; $help = 1 if $k eq "--help"; $rec = 1 if $del && $k =~ /^--(?:path|recursive)$/;
                next if $flag{$k};
                my $v = $seg->[$j++]; push @t, [defined $v ? $v->{v} : "", $k eq "--directory" ? $okdir : $ok] if $target{$k}; next }
              push @t, [$a, $ok];
            }
            next if $help;   # --help prints and exits
            $bad = 1 unless @t && !grep { !good(@$_) } @t;
          } } }
      print $rec ? "recursive" : $bad ? "deny" : $found ? "ok" : "none";' 2>/dev/null)
    [ "$VERDICT" = recursive ] && deny "$RECURSIVE"
    if [ -n "$AGENT" ]; then
      # Whatever the tokenizer concluded: a subagent command that runs bm (as a command word,
      # by path, or as the value of an assignment), names decisions and carries a write verb
      # is denied as a whole. Quoted strings are left out of this check, so a commit message or
      # a --content value that mentions bm and decisions does not trip it. Reads pass.
      NOQUOTE=$(printf '%s' "$CMD" | perl -0777 -pe 's/"(?:[^"\\]|\\.)*"/ /g; s/\x27[^\x27]*\x27/ /g')
      if printf '%s' "$NOQUOTE" | grep -qiE '(^|[;&|(`[:space:]]|\$\()([^[:space:];&|]*/)?(bm|basic-memory)(\.sh)?([[:space:]]|$)|=([^[:space:];&|]*/)?(bm|basic-memory)(\.sh)?([[:space:]]|$|;)' \
        && printf '%s' "$NOQUOTE" | grep -qi decisions \
        && printf '%s' "$NOQUOTE" | grep -qiwE 'write|edit|move|delete'; then
        deny "$DECISIONS A subagent command that calls bm, names decisions and writes, edits, moves or deletes is denied as a whole."
      fi
      case $VERDICT in
        ok|none) ;;
        "") [ -z "$MENTION" ] && ! printf '%s' "$STRIPPED" | grep -qiw tool || deny "$DECISIONS The command could not be checked." ;;
        *) deny "$DECISIONS Call bm by its name and name the note by its path in a writable space ($BRAIN_WRITABLE), for example learnings/x.md, never by its title or a variable." ;;
      esac
    fi
    ;;
  mcp__plugin_kitsune_brain__*)
    NAME=${TOOL##*__}
    if [ "$NAME" = bm_delete ] && printf '%s' "$INPUT" | jq -e '.tool_input // {} | ([.path, .dir_name, .folder, .directory, .dir] | any(. != null and . != "" and . != false)) or ((.recursive // false) != false)' >/dev/null 2>&1; then
      deny "$RECURSIVE"
    fi
    case $NAME in
      bm_write|bm_edit|bm_move|bm_delete)
        # A subagent names its target as a path in a writable space. Every target field Basic
        # Memory accepts is checked (identifier and file_path need a note path, the folder
        # fields may be a bare space), and a title or anything else is denied.
        if [ -n "$AGENT" ] && { [ -z "$ALT" ] || ! printf '%s' "$INPUT" | jq -e --arg alt "$ALT" '
            def norm: if type == "string" then ascii_downcase | sub("^memory://"; "") | sub("^brain/"; "") else null end;
            def ok($re): norm | . != null and test($re) and (test("(^|/)\\.\\.(/|$)") | not);
            (.tool_input // {}) | to_entries as $e
            | ([$e[] | select(.key | IN("identifier", "file_path")) | .value | ok("^(" + $alt + ")/[^/]")] +
               [$e[] | select(.key | IN("path", "dir_name", "folder", "directory", "dir", "destination", "destination_path", "destination_folder", "to", "new_path")) | .value
                | ok("^(" + $alt + ")(/|$)")]) | (length > 0 and all)' >/dev/null 2>&1; }; then
          deny "$DECISIONS Name the note by its path in a writable space ($BRAIN_WRITABLE), for example learnings/x.md, never by its title."
        fi
        ;;
    esac
    ;;
  Write|Edit|MultiEdit)
    [ -n "$BRAIN_DIR" ] || exit 0
    FILE=$(printf '%s' "$INPUT" | jq -r '.tool_input.file_path // ""' 2>/dev/null)
    [ -n "$FILE" ] || exit 0
    case $FILE in /*|[A-Za-z]:[\\/]*) ;; *) FILE="$BRAIN_CWD/$FILE" ;; esac
    # Windows (Git Bash): Claude Code names files as C:\x and BRAIN_DIR is /c/x. One form for both.
    if command -v cygpath >/dev/null 2>&1; then
      FILE=$(cygpath -u "$FILE" 2>/dev/null || printf '%s' "$FILE")
    fi
    # Resolve .. and symlinks: GNU realpath -m (Git Bash, Linux), else python3. A resolver that
    # prints nothing (the Windows Store stub answers python3) leaves the path as it is.
    if RESOLVED=$(realpath -m "$FILE" 2>/dev/null) && [ -n "$RESOLVED" ]; then FILE=$RESOLVED
    elif command -v python3 >/dev/null 2>&1; then
      RESOLVED=$(python3 -I -c 'import os, sys; print(os.path.realpath(sys.argv[1]))' "$FILE" 2>/dev/null) && [ -n "$RESOLVED" ] && FILE=$RESOLVED
    fi
    # Case-insensitive on both sides: APFS keeps case but ignores it.
    FILE=$(printf '%s' "$FILE" | tr '[:upper:]' '[:lower:]')
    BRAIN_L=$(printf '%s' "$BRAIN_DIR" | tr '[:upper:]' '[:lower:]')
    case $FILE in
      "$BRAIN_L/schema/"*|"$BRAIN_L/readme.md") ;;
      "$BRAIN_L"/*)
        deny "brain notes are written through Basic Memory, never by hand. Use bm tool write --identifier <path> --project brain for a new note, bm tool edit <path> --command <append|find_replace|...> --project brain for a change, or the brain MCP server." ;;
    esac
    ;;
esac
exit 0
