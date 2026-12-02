#!/bin/sh
# Xcode Cloud: runs after clone, before xcodebuild.
# ABKI has no code-generation step; the committed .xcodeproj is the source of truth.
set -e
echo "ci_post_clone: ABKI (BudgetKiller) — no code generation required."
if [ -n "${CI_PRIMARY_REPOSITORY_PATH:-}" ]; then
  cd "$CI_PRIMARY_REPOSITORY_PATH"
fi
test -f "BudgetKiller.xcodeproj/project.pbxproj"
test -d "BudgetKiller"
echo "ci_post_clone: project layout OK."