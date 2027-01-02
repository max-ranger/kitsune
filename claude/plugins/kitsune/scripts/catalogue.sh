#!/bin/bash
# Writes references/catalogue.md (R19): every skill and agent of the kitsune plugin, read
# from their frontmatter, plus the third-party skills in use from the block below. No hook reads
# the file since the router is gone: it is the one list of what a session can call, and test.sh keeps it current.
#   bash scripts/catalogue.sh           regenerate the file
#   bash scripts/catalogue.sh --check   exit 1 when the committed file is stale
set -u
PLUGIN=$(cd "$(dirname "$0")/.." && pwd)
OUT="$PLUGIN/references/catalogue.md"
export LC_ALL=C

# Third-party plugin skills in use, kept by hand: `plugin:skill<TAB>when it applies`.
# Update it when a plugin is installed or removed (README, "Third-party plugins in use").
THIRD_PARTY='impeccable:impeccable	Design, redesign, critique, audit or polish a frontend interface: layout, colour, typography, UX copy, accessibility.
frontend-design:frontend-design	Choose a distinctive visual direction when building a new UI or reshaping an existing one.
claude-md-management:claude-md-improver	Audit and improve the CLAUDE.md or AGENTS.md files of a repository.
claude-code-setup:claude-automation-recommender	Recommend Claude Code hooks, subagents, skills, plugins or MCP servers for a codebase.
vue-best-practices:vue-best-practices	Any Vue 3 task: components, Composition API with script setup, TypeScript, SSR.
vue-pinia-best-practices:vue-pinia-best-practices	Pinia stores, state management and reactivity with stores in Vue.
vue-router-best-practices:vue-router-best-practices	Vue Router 4: routes, params, navigation guards, route lifecycle.
vue-testing-best-practices:vue-testing-best-practices	Testing Vue: Vitest, Vue Test Utils, component tests, mocking, Playwright end to end.
vue-debug-guides:vue-debug-guides	Debugging Vue 3: runtime errors, warnings, async failures, hydration issues.
create-adaptable-composable:create-adaptable-composable	Write a library-grade Vue composable that takes plain values, refs or getters.
dart-flutter:dart-add-unit-test	Write or organize Dart unit tests with package:test.
dart-flutter:dart-build-cli-app	Build a command-line app in Dart.
dart-flutter:dart-collect-coverage	Collect Dart test coverage into an LCOV report.
dart-flutter:dart-fix-runtime-errors	Fix a Dart or Flutter runtime error from the running app and verify with a hot reload.
dart-flutter:dart-generate-test-mocks	Generate mocks with mockito and build_runner for Dart unit tests.
dart-flutter:dart-migrate-to-checks-package	Move Dart test assertions to package:checks.
dart-flutter:dart-resolve-package-conflicts	Fix a pub get that fails on incompatible package versions.
dart-flutter:dart-run-static-analysis	Run dart analyze and dart fix to clear warnings and lint issues.
dart-flutter:dart-setup-ffi-assets	Compile and package C or C++ code as Dart native assets.
dart-flutter:dart-use-doc-examples	Put external code examples into Dartdoc with the example directive.
dart-flutter:dart-use-ffigen	Generate Dart FFI bindings with ffigen instead of writing them by hand.
dart-flutter:dart-use-path-package	Handle file paths in Dart with package:path.
dart-flutter:dart-use-pattern-matching	Use Dart 3 patterns, records and switch expressions.
dart-flutter:dart-use-primary-constructors	Use Dart primary constructors.
dart-flutter:dart-write-documentation	Write Dart doc comments for public API.
dart-flutter:flutter-add-integration-test	Add Flutter integration tests that drive the running app.
dart-flutter:flutter-add-widget-preview	Add interactive widget previews to a Flutter project.
dart-flutter:flutter-add-widget-test	Write a Flutter widget test with WidgetTester.
dart-flutter:flutter-apply-architecture-best-practices	Structure or refactor a Flutter app into UI, logic and data layers.
dart-flutter:flutter-build-responsive-layout	Make a Flutter layout adapt to phone, tablet and desktop sizes.
dart-flutter:flutter-fix-layout-issues	Fix Flutter layout errors such as RenderFlex overflowed or unbounded height.
dart-flutter:flutter-implement-json-serialization	Write Flutter model classes with fromJson and toJson.
dart-flutter:flutter-setup-declarative-routing	Set up go_router and URL-based navigation in Flutter.
dart-flutter:flutter-setup-localization	Add localization to a Flutter app with flutter_localizations and intl.
dart-flutter:flutter-use-http-package	Call a REST API from Flutter with the http package.'

# fm <file> <key>: one frontmatter value, quotes removed, a folded or literal block joined into one line.
fm() {
  awk -v k="$2" '
    NR == 1 && $0 == "---" { fm = 1; next }
    fm && $0 == "---" { exit }
    !fm { exit }
    block { if ($0 ~ /^[ \t]/) { sub(/^[ \t]+/, ""); v = v (v == "" ? "" : " ") $0; next } else exit }
    index($0, k ":") == 1 {
      v = substr($0, length(k) + 2); sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v)
      if (v ~ /^[>|][-+]?$/) { v = ""; block = 1; next }
      if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v = substr(v, 2, length(v) - 2)
      found = 1; exit
    }
    END { if (found || block) print v }' "$1"
}

# row <name> <kind> <yes|no> <when>: one table row, pipes escaped.
row() {
  local when=${4//|/\\|}
  printf '| `%s` | %s | %s | %s |\n' "$1" "$2" "$3" "$when"
}

render() {
  cat <<'HEAD'
# Catalogue

Every skill and agent of the kitsune plugin and the third-party skills in use, generated by `scripts/catalogue.sh` from the skills' and agents' frontmatter and the third-party block in that script. Do not edit by hand: run the script, and `bash test.sh` fails while this file is stale.

`Model` says whether the model may invoke it: a skill through the Skill tool, an agent through the Agent tool. `no` means only Max can start it from the slash menu.

| Name | Kind | Model | When it applies |
|---|---|---|---|
HEAD
  {
    local f n model
    for f in "$PLUGIN"/skills/*/SKILL.md; do
      [ -f "$f" ] || continue
      n=$(fm "$f" name); [ -n "$n" ] || n=$(basename "$(dirname "$f")")
      model=yes; [ "$(fm "$f" disable-model-invocation)" = true ] && model=no
      row "kitsune:$n" skill "$model" "$(fm "$f" description)"
    done
    for f in "$PLUGIN"/agents/*.md; do
      [ -f "$f" ] || continue
      n=$(fm "$f" name); [ -n "$n" ] || n=$(basename "$f" .md)
      row "kitsune:$n" agent yes "$(fm "$f" description)"
    done
    printf '%s\n' "$THIRD_PARTY" | while IFS=$'\t' read -r n when; do
      [ -n "$n" ] && row "$n" skill yes "$when"
    done
  } | sort
}

if [ "${1:-}" = --check ]; then
  TMP=$(mktemp "${TMPDIR:-/tmp}/kitsune-catalogue.XXXXXX") || exit 1
  trap 'rm -f "$TMP"' EXIT
  render > "$TMP"
  if diff -u "$OUT" "$TMP" >&2; then exit 0; fi
  echo "references/catalogue.md is stale: run bash claude/plugins/kitsune/scripts/catalogue.sh" >&2
  exit 1
fi
render > "$OUT"
echo "wrote $OUT"
