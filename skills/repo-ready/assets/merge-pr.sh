#!/usr/bin/env bash
# Merge gate. Stands in for branch protection, which private repos only get on paid GitHub plans.
# Usage: scripts/merge-pr.sh <pr-number>
# Exit 0: merged. Exit 1: BLOCKED. Exit 3: READY, everything passed but the user must merge on GitHub.
set -euo pipefail

die() { echo "BLOCKED: $*" >&2; exit 1; }

pr=${1:-}
[[ $pr =~ ^[0-9]+$ ]] || die "usage: scripts/merge-pr.sh <pr-number>"
command -v jq >/dev/null || die "jq is not installed"

info=$(gh pr view "$pr" --json state,isDraft,baseRefName,headRefOid,changedFiles,additions,deletions,comments,isCrossRepository)
get() { jq -r "$1" <<<"$info"; }
sha=$(get .headRefOid)
default=$(gh repo view --json defaultBranchRef --jq .defaultBranchRef.name)

[[ $(get .state) == OPEN && $(get .isDraft) == false ]] || die "PR #$pr is not open and ready"
[[ $(get .baseRefName) == "$default" ]] || die "PR #$pr does not target $default"
# The checks run on this machine, so never run code from a stranger's fork.
[[ $(get .isCrossRepository) == false ]] || die "PR #$pr comes from a fork; the user must handle it"
# GitHub lists at most 3000 files per PR; beyond that the check below would miss some.
[[ $(get .changedFiles) -le 3000 ]] || die "too many files to check; the user must merge on GitHub"

# Read the list from the default branch, so a PR cannot loosen its own gate.
git fetch -q origin "$default"
base=$(git rev-parse FETCH_HEAD)
patterns=$(git show "$base:.github/sensitive-paths" | grep -Ev '^[[:space:]]*(#|$)') ||
  die ".github/sensitive-paths is missing or empty on $default"
files=$(gh api --paginate "repos/{owner}/{repo}/pulls/$pr/files?per_page=100" \
  --jq '.[] | .filename, (.previous_filename // empty)')
rc=0
hits=$(grep -Ei -e "$patterns" <<<"$files") || rc=$?
[[ $rc -le 1 ]] || die "invalid pattern in .github/sensitive-paths"

# Only the last non-empty line of a comment counts, so quoted examples are ignored.
verdict=$(jq -r --arg sha "$sha" '
  [.comments[]
   | select(.authorAssociation | IN("OWNER", "MEMBER", "COLLABORATOR"))
   | .body | gsub("\r"; "") | split("\n") | map(select(test("\\S"))) | last // ""
   | select(startswith("VERDICT: ") and contains("sha=" + $sha))] | last // ""' <<<"$info")

case $verdict in
  "VERDICT: APPROVE sha=$sha sensitive=no") ;;
  "VERDICT: APPROVE sha=$sha sensitive=yes") hits=${hits:-"(marked by the reviewer)"} ;;
  "")
    # SKILL.md files are instructions for agents, not documentation.
    if [[ -n $hits ]] || grep -Eqvi '\.md$' <<<"$files" || grep -Eqi '(^|/)SKILL\.md$' <<<"$files" || (($(get '.additions + .deletions') > 20)); then
      die "no review for the current commit $sha"
    fi ;;
  *) die "the review of $sha did not approve it" ;;
esac

# Local CI: test what will land (PR + current default branch) in a clean copy.
git fetch -q origin "refs/pull/$pr/head"
git cat-file -e "$sha^{commit}" 2>/dev/null || die "commit $sha is not available, try again"
dir=$(mktemp -d)
trap 'git worktree remove --force "$dir"' EXIT
git worktree add -q --detach "$dir" "$sha"
git -C "$dir" merge -q --no-commit --no-ff "$base" || die "conflicts with $default, update the branch"
(cd "$dir" && CI=true bash scripts/ci.sh </dev/null) || die "scripts/ci.sh failed in a clean copy"

now=$(git ls-remote origin "refs/heads/$default" | cut -f1)
[[ $now == "$base" ]] || die "$default changed while the checks were running, run this again"

if [[ -n $hits ]]; then
  [[ $(gh pr view "$pr" --json headRefOid --jq .headRefOid) == "$sha" ]] || die "the PR changed while the checks were running, run this again"
  echo "READY: review and checks passed for $sha. Sensitive change, the user must merge on GitHub:"$'\n'"$hits"
  exit 3
fi

# Fails if someone pushed to the PR after the checks above.
gh pr merge "$pr" --squash --match-head-commit "$sha"
