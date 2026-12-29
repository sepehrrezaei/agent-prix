#!/bin/bash
# Starts the built app and checks that it runs and answers, with its menu bar
# icon shown and hidden. Run build-app.sh first. GitHub Actions runs this. Do
# not run it beside your own copy of the app: only one can run at a time.
set -euo pipefail
cd "$(dirname "$0")/.."
app=$(ls -d dist/*.app)
main=$(ls "$app"/Contents/MacOS/*)
status=$(ls "$app"/Contents/Helpers/*-status)
settings="$HOME/Library/Application Support/$(basename "$main")/settings.json"
if [ -e "$settings" ] || ! "$status" | grep -q "does not answer"; then
    echo "The app is already used on this Mac, so nothing was tried." >&2
    exit 1
fi

# From here on, leave nothing behind, however this ends.
pid=
finish() {
    if [ -n "$pid" ]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
        pid=
    fi
}
trap 'finish; rm -f "$settings"' EXIT

try() {
    "$main" "$@" &
    pid=$!
    sleep 4
    kill -0 "$pid" || { echo "The app ended by itself: $*" >&2; exit 1; }
}

for shown in true false; do
    mkdir -p "$(dirname "$settings")"
    echo "{\"showsInMenuBar\": $shown}" > "$settings"
    try
    report=$("$status")
    finish
    if grep -q "does not answer" <<< "$report"; then
        echo "The app does not answer the status command." >&2
        exit 1
    fi
    echo "Runs with its icon shown: $shown"
done
rm "$settings"
try --demo every-tank
finish
echo "Runs the demo"
