#!/usr/bin/env bash
# Pull main and every other worktree's branch (prototypes, website) in one go.
#
#   bash tool/pull_all.sh
#
# A plain `git pull` on main downloads every branch but moves only main; the
# worktrees beside it (../thrower_app-simulator-prototype and so on) stay put.
# This fetches once, then fast-forwards each worktree that is behind. It never
# merges or rebases: a worktree with local changes or its own new commits is
# skipped and reported, for a person to sort out.
set -u
cd "$(git rev-parse --show-toplevel)" || exit 1
git fetch --prune origin || exit 1

status=0
while read -r line; do
  case "$line" in
    worktree\ *) wt="${line#worktree }" ;;
    branch\ *)
      br="${line#branch refs/heads/}"
      up="$(git -C "$wt" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null)"
      if [ -z "$up" ]; then
        echo "-  $br: no upstream ($wt)"; continue
      fi
      behind="$(git -C "$wt" rev-list --count HEAD.."$up")"
      ahead="$(git -C "$wt" rev-list --count "$up"..HEAD)"
      if [ "$behind" = 0 ]; then
        echo "ok $br: up to date${ahead:+ ($ahead to push)}" | sed 's/ (0 to push)//'
      elif [ "$ahead" != 0 ]; then
        echo "!! $br: $ahead local and $behind new commits; not touched ($wt)"; status=1
      elif [ -n "$(git -C "$wt" status --porcelain --untracked-files=no)" ]; then
        echo "!! $br: $behind new commits but local changes; not touched ($wt)"; status=1
      else
        git -C "$wt" merge --ff-only -q "$up" && echo "ok $br: pulled $behind commit(s)"
      fi
      ;;
  esac
done < <(git worktree list --porcelain)
exit $status
