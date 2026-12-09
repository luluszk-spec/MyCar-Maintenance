#!/bin/sh
# Xcode Cloud: the .xcodeproj is not committed, so generate it from project.yml
# after the repository is cloned.
set -eu

if ! command -v xcodegen >/dev/null 2>&1; then
    brew install xcodegen
fi

cd "$(dirname "$0")/.."
xcodegen generate
