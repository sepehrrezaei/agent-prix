#!/bin/bash
# Builds a test copy of the app under another name, and uses it like a person
# does. Only made-up agents and settings take part. See docs/end-to-end-tests.md.
#
#   scripts/e2e.sh                  runs everything
#   scripts/e2e.sh Backup           runs only what has "Backup" in its name
set -euo pipefail
case "${E2E_LANGUAGE-en}" in
    en|nl) ;;
    *) echo "E2E_LANGUAGE must be en or nl." >&2; exit 2 ;;
esac
cd "$(dirname "$0")/.."
# TestCopy in Tests/EndToEndTests has the same names.
name="Agent Prix Test"
slug=agent-prix-test
bundle_id=io.github.sepehrrezaei.agent-prix.test
work="$PWD/.build/e2e"
source="$work/source"

# Only what is mounted inside the made-up home folders. A backup that a person has
# opened is in /Volumes, whatever its name is, and stays open.
mounted() {
    mount | sed -n -E "s#^/dev/[^ ]+ on ((/System/Volumes/Data)?/Users/Shared/$slug-[^ ]+) \\(.*#\\1#p"
}

clean() {
    pkill -x "$slug" 2>/dev/null || true
    defaults delete "$bundle_id" > /dev/null 2>&1 || true
    # A run that was stopped can leave a backup open, and then nothing deletes it.
    mounted | while IFS= read -r volume; do
        hdiutil detach "$volume" -force > /dev/null 2>&1 < /dev/null || true
    done
    rm -rf "$HOME/.$slug" /Users/Shared/"$slug"-* || {
        echo "Cannot delete the folders of an earlier run, /Users/Shared/$slug-…. A restart of the Mac helps." >&2
        return 1
    }
}
clean
trap clean EXIT
rm -rf "$work/failures"

# A copy of the code, because the name of the app is part of it. Only what
# changed is copied, so the next run builds faster.
mkdir -p "$source/scripts"
identity=Sources/RaceCore/AppIdentity.swift
rsync -a --delete --exclude /RaceCore/AppIdentity.swift Sources/ "$source/Sources/"
rsync -a --delete Tests/ "$source/Tests/"
rsync -a --delete Icon/ "$source/Icon/"
cp Package.swift LICENSE CREDITS.md "$source/"
cp scripts/build-app.sh "$source/scripts/"
sed -e "s/\(displayName = \)\".*\"/\1\"$name\"/" -e "s/\(slug = \)\".*\"/\1\"$slug\"/" \
    -e "s/\(bundleIdentifier = \)\".*\"/\1\"$bundle_id\"/" "$identity" > "$work/AppIdentity.swift"
# Never go on with the real name: the tests would then use the real folders.
for value in "$name" "$slug" "$bundle_id"; do
    grep -q "= \"$value\"" "$work/AppIdentity.swift" || { echo "Cannot rename the test copy" >&2; exit 1; }
done
cmp -s "$work/AppIdentity.swift" "$source/$identity" || cp "$work/AppIdentity.swift" "$source/$identity"
"$source/scripts/build-app.sh"

swift build --build-tests
export E2E_APP="$source/dist/$name.app" E2E_FAILURES="$work/failures"
if [ -n "${1:-}" ]; then
    names="$(swift test list --skip-build 2>/dev/null || true)"
    if [ -n "$names" ] && ! grep -Eq "EndToEndTests.*$1" <<< "$names"; then
        echo "No end-to-end test has \"$1\" in its name." >&2
        exit 1
    fi
fi
# The two that make the others safe and possible.
swift test --skip-build --no-parallel --filter 'EndToEndTests.*(mayUseOtherApps|mayNotWriteInTheRealHomeFolder)'
echo "Please leave the pointer and the keyboard alone until this ends."
swift test --skip-build --no-parallel --filter "EndToEndTests.*${1:-}"
