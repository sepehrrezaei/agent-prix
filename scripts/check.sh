#!/bin/bash
# Builds everything and runs all tests. GitHub Actions runs the same command.
set -euo pipefail
cd "$(dirname "$0")/.."
/usr/bin/python3 -I scripts/recording/test-recording.py
swift build --build-tests
swift test --skip-build --parallel
