#!/bin/bash
# What the global instructions cost in words: CLAUDE.md and each rule file of the folder given, split
# into the files that load in every session and every agent (no paths: header) and the files that
# load once a matching file inside the project is touched. By hand, in test.sh with --check, and in
# the installer after its copy.
#   bash scripts/instruction-load.sh [--check <words>] [<folder that holds CLAUDE.md and rules/>]
# Without a folder it reads the checkout's claude/. A header is not counted. With --check it exits 1
# when the always-on files hold more words than the number given, and says what to do about it.
set -u
usage() { echo "usage: instruction-load.sh [--check <words>] [<folder that holds CLAUDE.md and rules/>]" >&2; exit 2; }
MAX=""
if [ "${1:-}" = --check ]; then
  MAX=${2:-}
  case $MAX in ''|*[!0-9]*) usage ;; esac
  shift 2
fi
[ $# -le 1 ] || usage
DIR=${1:-$(dirname "${BASH_SOURCE[0]}")/../../..}
[ -f "$DIR/CLAUDE.md" ] || { echo "instruction-load: the folder holds no CLAUDE.md" >&2; exit 2; }
perl -e '
  use strict;
  my ($dir, $max) = @ARGV;
  my @files = ("CLAUDE.md");
  if (opendir(my $dh, "$dir/rules")) { push @files, map { "rules/$_" } sort grep { /\.md\z/ } readdir $dh; closedir $dh }
  my (%words, %count, @rows);
  for my $name (@files) {
    open(my $fh, "<", "$dir/$name") or next;
    my $text = do { local $/; <$fh> }; close $fh;
    $text = "" unless defined $text;
    my $kind = "always on";
    # A rule loads with matching files only when its header names paths. CLAUDE.md always loads.
    if ($name ne "CLAUDE.md" && $text =~ /\A---\n(.*?\n)---\n/s) {
      my $header = $1;
      if ($header =~ /^paths:/m) { $kind = "with files"; $text =~ s/\A---\n.*?\n---\n//s }
    }
    my $n = () = $text =~ /\S+/g;
    $words{$kind} += $n; $count{$kind}++;
    # A file name is text from outside: every character but the plain ones is shown escaped.
    (my $shown = $name) =~ s/([^A-Za-z0-9._\/-])/sprintf("\\x%02x", ord $1)/ge;
    push @rows, [$kind, $n, $shown];
  }
  for my $r (sort { $a->[0] cmp $b->[0] || $b->[1] <=> $a->[1] || $a->[2] cmp $b->[2] } @rows) {
    printf "%-10s %5d  %s\n", @$r;
  }
  printf "Always on: %d words in %d files. With matching files: %d words in %d files.\n",
    $words{"always on"} // 0, $count{"always on"} // 0, $words{"with files"} // 0, $count{"with files"} // 0;
  if (length $max && ($words{"always on"} // 0) > $max) {
    printf STDERR "instruction-load: the always-on files hold %d words, over the budget of %d. Give the new text a paths: header for the files it is about, or move its detail to a file that is read on demand. Raising the number is a decision for Max, with the reason in the pull request.\n", $words{"always on"}, $max;
    exit 1;
  }
' "$DIR" "$MAX"
