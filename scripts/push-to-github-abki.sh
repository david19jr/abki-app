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

GITHUB_REPO_SLUG="${GITHUB_REPO_SLUG:-david19jr/abki-app}"

if ! "$GH" repo view "$GITHUB_REPO_SLUG" &>/dev/null; then
  "$GH" repo create "$GITHUB_REPO_SLUG" --private --source="$REPO_ROOT" --remote=origin --push
else
  cd "$REPO_ROOT"
  "$GIT" remote set-url origin "https://github.com/${GITHUB_REPO_SLUG}.git"
  "$GIT" -c credential.helper= -c credential.helper="!$GH auth git-credential" push -u origin main
fi

echo "Done: https://github.com/${GITHUB_REPO_SLUG}"