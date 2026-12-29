#!/bin/bash
# Builds the app, puts it in the Applications folder and opens it. Run it again
# after `git pull` to update. Settings and connected agents stay as they are,
# because the app keeps both outside itself.
#
# Another folder can be given: scripts/install.sh ~/Applications
set -euo pipefail
folder=${1:-/Applications}
mkdir -p "$folder"
folder=$(cd "$folder" && pwd -P)
cd "$(dirname "$0")/.."
if [ ! -w "$folder" ]; then
    echo "You may not change $folder. Try: scripts/install.sh ~/Applications" >&2
    exit 1
fi

slug=$(sed -n 's/.*static let slug = "\(.*\)"/\1/p' Sources/RaceCore/AppIdentity.swift)
lock="${TMPDIR:-/tmp}/$slug-install"
if ! mkdir "$lock" 2> /dev/null; then
    echo "Another install is running. If not, delete $lock and try again." >&2
    exit 1
fi
work=""
place=""
# Also runs after a failure or Control-C. It deletes only what this run made,
# and never leaves the folder without the app that was there.
finish() {
    if [ -n "$work" ]; then
        if [ -e "$work/old" ] && [ ! -e "$place" ] && ! mv "$work/old" "$place"; then
            echo "The earlier version is in $work/old. Please move it to $place." >&2
        else
            rm -rf "$work"
        fi
    fi
    rmdir "$lock"
}
trap finish EXIT

# The last line is the place of the app. There can be older ones beside it.
built=$(./scripts/build-app.sh | tee -a /dev/stderr | tail -1)
place="$folder/$(basename "$built")"
bundle_id() { plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null || true; }
if [ -e "$place" ] && [ "$(bundle_id "$place")" != "$(bundle_id "$built")" ]; then
    echo "$place is another app, so nothing was changed." >&2
    exit 1
fi

# The whole copy is there before the old one goes.
work=$(mktemp -d "$folder/.$slug-install.XXXXXX")
ditto "$built" "$work/new"

# Only one copy can run at a time, wherever it was started from.
name=$(basename "$built"/Contents/MacOS/*)
is_running() { pgrep -x -U "$(id -u)" "$name" > /dev/null; }
if pkill -x -U "$(id -u)" "$name"; then
    for _ in $(seq 100); do
        is_running || break
        sleep 0.1
    done
fi
if is_running; then
    echo "The app that is open does not quit, so nothing was changed. Quit it and try again." >&2
    exit 1
fi
if [ -e "$place" ]; then mv "$place" "$work/old"; fi
if ! mv "$work/new" "$place"; then
    echo "The new version could not be put in place, so the folder stays as it was." >&2
    exit 1
fi
open "$place"
echo "Installed $place"
