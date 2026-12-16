#!/bin/bash
# link_issue.sh: adds "Closes #N" to a PR's description, N taken from a title like `feat(DEV-7): ...`.
# GitHub then shows the issue under the PR's "Development" and closes it on merge. CI runs it on PRs.
#   PR_NUMBER=12 PR_TITLE='feat(DEV-7): bla bla' scripts/link_issue.sh
# Needs gh, logged in or with GH_TOKEN set.
set -eu

issue=$(printf '%s' "$PR_TITLE" | sed -nE 's/^[a-z]+\(DEV-([0-9]+)\)!?:.*/\1/p')
[ -n "$issue" ] || { echo "No DEV-<n> scope in the PR title, nothing to link."; exit 0; }

is_issue=$(gh api "repos/{owner}/{repo}/issues/$issue" --jq '.pull_request == null' 2>/dev/null) || is_issue=false
[ "$is_issue" = true ] || { echo "Issue #$issue does not exist."; exit 1; }

body=$(gh api "repos/{owner}/{repo}/pulls/$PR_NUMBER" --jq '.body // ""')
if printf '%s\n' "$body" | tr -d '\r' | grep -qix "closes #$issue"; then
  echo "PR #$PR_NUMBER already closes #$issue."
  exit 0
fi

gh api -X PATCH "repos/{owner}/{repo}/pulls/$PR_NUMBER" -f body="$body

Closes #$issue" > /dev/null
echo "Linked PR #$PR_NUMBER to issue #$issue."
