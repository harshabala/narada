#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <pr-number-or-branch>" >&2
  exit 1
fi

PR="$1"

echo "=== Gated Merge for PR #$PR ==="

# 1. Fetch latest state from origin
git fetch origin main

# 2. Get PR details
PR_JSON=$(gh pr view "$PR" --json number,headRefName,baseRefName,mergeable,state,headRefOid)
PR_STATE=$(echo "$PR_JSON" | bun -e 'console.log(JSON.parse(require("fs").readFileSync(0, "utf-8")).state)')
HEAD_BRANCH=$(echo "$PR_JSON" | bun -e 'console.log(JSON.parse(require("fs").readFileSync(0, "utf-8")).headRefName)')
HEAD_SHA=$(echo "$PR_JSON" | bun -e 'console.log(JSON.parse(require("fs").readFileSync(0, "utf-8")).headRefOid)')

if [[ "$PR_STATE" != "OPEN" ]]; then
  echo "Error: PR #$PR is not open (current state: $PR_STATE)" >&2
  exit 1
fi

echo "PR #$PR: branch '$HEAD_BRANCH', head SHA $HEAD_SHA"

# 3. Check if head branch needs updating against origin/main
MAIN_SHA=$(git rev-parse origin/main)
COMMON_ANCESTOR=$(git merge-base "$HEAD_SHA" "$MAIN_SHA" || echo "")

if [[ "$COMMON_ANCESTOR" != "$MAIN_SHA" ]]; then
  echo "Branch '$HEAD_BRANCH' is behind origin/main ($MAIN_SHA)."
  echo "Updating branch on origin/main..."
  
  # Fetch head branch
  git fetch origin "$HEAD_BRANCH"
  TMP_WORKTREE=$(mktemp -d -t narada-merge-update-XXXXXX)
  git worktree add "$TMP_WORKTREE" "origin/$HEAD_BRANCH"
  (
    cd "$TMP_WORKTREE"
    git merge --no-edit "$MAIN_SHA"
    git push origin "HEAD:$HEAD_BRANCH"
  )
  git worktree remove --force "$TMP_WORKTREE"
  echo "Branch '$HEAD_BRANCH' updated and pushed."
  sleep 3
fi

# 4. Watch PR checks on updated branch
echo "Waiting for CI checks on PR #$PR..."
gh pr checks "$PR" --watch

# Verify checks all succeeded
CHECKS_PASS=true
gh pr checks "$PR" || CHECKS_PASS=false
if [[ "$CHECKS_PASS" != "true" ]]; then
  echo "Error: CI checks on PR #$PR failed or incomplete." >&2
  exit 1
fi

echo "✓ All checks green on PR #$PR. Proceeding with squash merge..."

# 5. Merge PR with squash and delete branch
gh pr merge "$PR" --squash --delete-branch --admin

# 6. Verify merge commit on origin/main
git fetch origin main
NEW_MAIN_SHA=$(git rev-parse origin/main)
echo "Merged into main at commit: $NEW_MAIN_SHA"

# 7. Wait for and confirm CI run on main
echo "Watching CI workflow on main ($NEW_MAIN_SHA)..."
MAX_ATTEMPTS=60
ATTEMPT=0
RUN_ID=""

while [[ $ATTEMPT -lt $MAX_ATTEMPTS ]]; do
  RUNS_JSON=$(gh run list --branch main --limit 10 --json databaseId,headSha,status,conclusion)
  RUN_ID=$(echo "$RUNS_JSON" | bun -e "
    const runs = JSON.parse(require('fs').readFileSync(0, 'utf-8'));
    const match = runs.find(r => r.headSha === '$NEW_MAIN_SHA');
    if (match) console.log(match.databaseId);
  ")
  if [[ -n "$RUN_ID" ]]; then
    break
  fi
  ATTEMPT=$((ATTEMPT + 1))
  sleep 3
done

if [[ -z "$RUN_ID" ]]; then
  echo "Warning: could not locate GitHub Actions run for commit $NEW_MAIN_SHA on main."
  exit 0
fi

echo "Found workflow run ID $RUN_ID on main. Watching completion..."
gh run watch "$RUN_ID"

# 8. Report final main CI result
FINAL_STATUS=$(gh run view "$RUN_ID" --json conclusion -q '.conclusion')
if [[ "$FINAL_STATUS" == "success" ]]; then
  echo "=================================================="
  echo "✓ SUCCESS: main is GREEN at commit $NEW_MAIN_SHA"
  echo "=================================================="
else
  echo "=================================================="
  echo "✗ FAILURE: main CI finished with: $FINAL_STATUS"
  echo "=================================================="
  exit 1
fi
