#!/usr/bin/env bash
# Deletes everything a merged PR leaves behind: its remote branch, its local branch, the delegates' branches and
# their worktrees. `git branch --merged` can't do it: after a squash merge the commits are never in main.
#
#   cleanup.sh <pr number> [other local branches of the same work, such as t3/...]
#
# It deletes nothing whose commits aren't all in the PR, and no worktree with uncommitted changes.
# Pass only branches whose agent has finished.
set -euo pipefail

pr="${1:?usage: cleanup.sh <pr number> [branch...]}"
shift

read -r state head < <(gh pr view "$pr" --json state,headRefName --jq '"\(.state) \(.headRefName)"')
if [[ "$state" != MERGED ]]; then
  echo "PR #$pr is $state, not MERGED: nothing deleted" >&2
  exit 1
fi

git fetch --quiet --prune origin
git fetch --quiet origin "refs/pull/$pr/head"
pr_head=$(git rev-parse FETCH_HEAD)
failed=0

for branch in "$head" "$@"; do
  if [[ "$branch" == main ]]; then continue; fi
  git show-ref --verify --quiet "refs/heads/$branch" || continue

  # Commits with no equivalent (same patch, so rebases are fine) in the PR
  if git cherry "$pr_head" "$branch" | grep -q '^+'; then
    echo "KEPT $branch: it has commits that aren't in PR #$pr" >&2
    failed=1
    continue
  fi

  worktree=$(git worktree list --porcelain |
    awk -v ref="refs/heads/$branch" '/^worktree /{w=substr($0, 10)} /^branch /{if ($2 == ref) print w}')
  if [[ -n "$worktree" ]] && ! git worktree remove "$worktree"; then
    echo "KEPT $branch: its worktree $worktree can't be removed" >&2
    failed=1
    continue
  fi

  git branch -D "$branch"
done

# The repo deletes merged branches on its own; this covers the times it didn't, unless someone pushed after the merge
remote=$(git ls-remote origin "refs/heads/$head" | cut -f1)
if [[ "$head" != main && -n "$remote" ]]; then
  if [[ "$remote" == "$pr_head" ]]; then
    git push origin --delete "$head"
  else
    echo "KEPT origin/$head: it moved after the merge" >&2
    failed=1
  fi
fi

git worktree prune
exit "$failed"
