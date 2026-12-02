#!/bin/bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GIT="${GIT:-/Library/Developer/CommandLineTools/usr/bin/git}"
GH="$(command -v gh 2>/dev/null || true)"
if [ -z "$GH" ] && [ -x /opt/homebrew/bin/gh ]; then
  GH=/opt/homebrew/bin/gh
fi
if [ -z "$GH" ]; then
  echo "Install GitHub CLI: brew install gh && gh auth login"
  exit 1
fi

if ! "$GH" auth status &>/dev/null; then
  echo "GitHub CLI not authenticated. Run: $GH auth login --hostname github.com --git-protocol ssh --web"
  exit 1
fi

OWNER_REPO="$("$GH" api user --jq .login)/ABKI"
if ! "$GH" repo view "$OWNER_REPO" &>/dev/null; then
  "$GH" repo create "$OWNER_REPO" --private --source="$REPO_ROOT" --remote=origin --push
else
  cd "$REPO_ROOT"
  "$GIT" remote set-url origin "git@github.com:${OWNER_REPO}.git"
  "$GIT" push -u origin main
fi

echo "Done: https://github.com/${OWNER_REPO}"