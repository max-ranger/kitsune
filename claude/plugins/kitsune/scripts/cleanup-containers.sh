#!/bin/bash
# Removes what docker holds for a merged branch, and only what says it is that branch's
# (rules/git.md). With <slug> the project, a hyphen and the branch with its slashes as hyphens,
# a container, network or volume is the branch's when
#   its name is exactly <slug>,
#   it belongs to the compose project <slug> (compose's own label com.docker.compose.project), or
#   it carries the label kitsune.cleanup=<slug>.
# A name that only starts with <slug> says nothing: kitsune-feat-auth-v2-db-1 starts with the
# slug of feat/auth and is another branch's. Such a resource without either label is left alone
# and named on stderr. Docker compares the labels, by their whole value.
#   bash scripts/cleanup-containers.sh kitsune feat/second-brain
# Containers first (they hold the rest), then networks, then volumes. Prints each name it
# removed. Exit 0 with nothing to remove, and when docker is not installed or not running: the
# git cleanup never waits for docker. Exit 1 with the reason on stderr when a removal fails, or
# when another branch of this repo gives the same slug, in which case nothing is removed.
set -u
[ $# -eq 2 ] && [ -n "$1" ] && [ -n "$2" ] || { echo "usage: cleanup-containers.sh <project> <branch>" >&2; exit 2; }
slug="$1-${2//\//-}"
command -v docker >/dev/null 2>&1 || exit 0
docker info >/dev/null 2>&1 || exit 0
# A name from outside, with every byte that is no printable ASCII shown as ?.
shown() { printf '%s' "$1" | LC_ALL=C tr -c ' -~' '?'; }

# feat/a-b and feat-a/b give one slug. While both exist no name and no label says whose a resource is.
if git rev-parse --git-dir >/dev/null 2>&1; then
  while IFS= read -r ref; do
    case $ref in
      refs/heads/*) name=${ref#refs/heads/} ;;
      refs/remotes/*/*) name=${ref#refs/remotes/*/} ;;
      *) continue ;;
    esac
    if [ "$name" != "$2" ] && [ "${name//\//-}" = "${2//\//-}" ]; then
      printf 'cleanup-containers: the branch %s gives the name %s too, so nothing is removed\n' "$(shown "$name")" "$(shown "$slug")" >&2
      exit 1
    fi
  done < <(git for-each-ref --format='%(refname)' refs/heads refs/remotes 2>/dev/null)
fi

rc=0
left=()
# remove <name field> <list command...> -- <remove command...>
remove() {
  local field=$1 n rest; shift
  local -a list=() rm=() names=()
  while [ $# -gt 0 ] && [ "$1" != -- ]; do list+=("$1"); shift; done
  shift; rm=("$@")
  while IFS= read -r n; do [ -n "$n" ] && names+=("$n"); done < <({
    docker "${list[@]}" --format "{{.$field}}" | grep -Fx -- "$slug"
    docker "${list[@]}" --format "{{.$field}}" --filter "label=com.docker.compose.project=$slug"
    docker "${list[@]}" --format "{{.$field}}" --filter "label=kitsune.cleanup=$slug"
  } 2>/dev/null | sort -u)
  # What only starts with the slug and carries neither label: nobody's by any sign, so it stays and is named.
  while IFS= read -r n; do
    rest=${n#*|}; n=${n%%|*}
    case $n in "$slug"[-_]*) [ -z "$rest" ] && left+=("$n") ;; esac
  done < <(docker "${list[@]}" --format "{{.$field}}|{{.Label \"com.docker.compose.project\"}}{{.Label \"kitsune.cleanup\"}}" 2>/dev/null)
  [ ${#names[@]} -gt 0 ] || return 0
  if docker "${rm[@]}" "${names[@]}" >/dev/null; then printf '%s\n' "${names[@]}"; else rc=1; fi
}
remove Names ps -a -- rm -f -v
remove Name network ls -- network rm
remove Name volume ls -- volume rm
if [ ${#left[@]} -gt 0 ]; then
  printf 'cleanup-containers: left alone, no label says they are of %s:' "$(shown "$2")" >&2
  for n in "${left[@]}"; do printf ' %s' "$(shown "$n")" >&2; done
  printf '\n' >&2
fi
exit $rc
