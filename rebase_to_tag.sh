#!/usr/bin/env bash
# Replay this branch's own commits onto another upstream tag, in a new branch.
#
# Branches here are named <prefix>/<tag> after the upstream tag they are based
# on, e.g. colivier/v2026.323.32542.  From such a branch,
#
#   ./rebase_to_tag.sh v2026.914.233613
#
# creates colivier/v2026.914.233613 with the same commits on top of the new
# tag, and leaves the current branch as it is.
set -euo pipefail

upstream=origin

# The rebase checks out other revisions of this file while it is running, so
# bash has to have read all of it first: everything lives in a function, and
# the shell exits on the line that calls it.
main() {
  if [[ $# -ne 1 ]]; then
    echo "Usage: ${0##*/} <new-tag>" >&2
    exit 2
  fi
  local new_tag="$1"

  cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

  local branch
  if ! branch="$(git symbolic-ref --quiet --short HEAD)" || [[ "${branch}" != */* ]]; then
    echo "Check out a branch named <prefix>/<tag> first." >&2
    exit 1
  fi
  local old_tag="${branch##*/}"
  local new_branch="${branch%/*}/${new_tag}"

  if git show-ref --verify --quiet "refs/heads/${new_branch}"; then
    echo "Branch ${new_branch} already exists." >&2
    exit 1
  fi
  if ! git diff --quiet --ignore-submodules HEAD --; then
    echo "Commit or stash your changes first." >&2
    exit 1
  fi

  local tag
  for tag in "${old_tag}" "${new_tag}"; do
    if ! git rev-parse --quiet --verify "refs/tags/${tag}^{commit}" >/dev/null &&
      ! git fetch --no-tags "${upstream}" "refs/tags/${tag}:refs/tags/${tag}"; then
      echo "Tag ${tag} is neither here nor on ${upstream}." >&2
      exit 1
    fi
  done
  if ! git merge-base --is-ancestor "${old_tag}" HEAD; then
    echo "${branch} is not based on ${old_tag}." >&2
    exit 1
  fi

  echo "Replaying $(git rev-list --count "${old_tag}..HEAD") commits from ${branch} onto ${new_tag} as ${new_branch}."
  git branch --no-track "${new_branch}"
  if ! git rebase --onto "${new_tag}" "${old_tag}" "${new_branch}"; then
    printf '%s\n' "" \
      "The rebase stopped. Resolve the conflicts and run 'git rebase --continue'," \
      "repeating until it finishes. To give up instead:" \
      "  git rebase --abort && git switch ${branch} && git branch -d ${new_branch}" >&2
    exit 1
  fi

  echo "Now on ${new_branch}. Bring the submodules along with:"
  echo "  git submodule update --init --recursive"
}

main "$@"; exit
