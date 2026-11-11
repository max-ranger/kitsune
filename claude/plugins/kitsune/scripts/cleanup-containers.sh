#!/bin/bash
# Removes what docker holds under a merged branch's name (rules/git.md: a container
# that exists for one branch is named <project>-<branch slug>, alone or as a prefix
# before - or _, which is also how compose names its networks and volumes).
#   bash scripts/cleanup-containers.sh kitsune feat/second-brain
# Containers first (they hold the rest), then networks, then volumes. Prints each
# name it removed. Exit 0 with nothing to remove, and when docker is not installed
# or not running: the git cleanup never waits for docker. A removal that fails
# prints docker's message on stderr and exits 1.
set -u
[ $# -eq 2 ] && [ -n "$1" ] && [ -n "$2" ] || { echo "usage: cleanup-containers.sh <project> <branch>" >&2; exit 2; }
slug="$1-${2//\//-}"
command -v docker >/dev/null 2>&1 || exit 0
docker info >/dev/null 2>&1 || exit 0
# Docker's name filter is a regular expression: anchor it, and a dot in a branch name is a dot.
re="^$(printf '%s' "$slug" | sed 's/[][\.*^$+?(){}|/]/\\&/g')([-_]|\$)"
rc=0

# remove <list command...> -- <remove command...>: every name the list gives goes to the remove command.
remove() {
  local -a list=() rm=() names=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do list+=("$1"); shift; done
  shift; rm=("$@")
  while IFS= read -r n; do [ -n "$n" ] && names+=("$n"); done < <(docker "${list[@]}" --filter "name=$re" 2>/dev/null)
  [ ${#names[@]} -gt 0 ] || return 0
  if docker "${rm[@]}" "${names[@]}" >/dev/null; then printf '%s\n' "${names[@]}"; else rc=1; fi
}
remove ps -a --format '{{.Names}}' -- rm -f -v
remove network ls --format '{{.Name}}' -- network rm
remove volume ls --format '{{.Name}}' -- volume rm
exit $rc
