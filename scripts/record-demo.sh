#!/bin/bash
# Draws the pictures of the README from the demo, into docs/pictures. It needs
# no permission to record the screen, and shows no private data.
set -euo pipefail
cd "$(dirname "$0")/.."
FILM="$PWD/docs/pictures" swift test --filter DemoFilmTests
ls -lh docs/pictures
