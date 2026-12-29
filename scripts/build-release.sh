#!/bin/bash
# Makes the download for a GitHub release, from the code as it is committed:
#
#     scripts/build-release.sh 1.0.0
#
# dist/ then holds the zip file and the text for the release page. Nothing is
# published: the last lines say how to do that. See docs/making-a-release.md.
#
# --test makes a copy to try the download with. It has its own name and
# folders, and cannot connect agents, so it changes nothing of the real app or
# the agents. Never publish it.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "$1" >&2; exit 1; }
version=${1:-}
test_copy=${2:-}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Say which version, like this: scripts/build-release.sh 1.0.0"
[ -z "$test_copy" ] || [ "$test_copy" = --test ] || fail "Unknown option: $test_copy"
[ -z "$(git status --porcelain)" ] || fail "Commit your changes first. A release holds only what is committed."

# The programs name the folder they were built in. This one says nothing about
# the person who built them, and holds only what is committed.
work=$(mktemp -d /private/tmp/release.XXXXXX)
[ -n "$work" ] || fail "There is no throwaway folder"
trap 'rm -rf "$work"' EXIT
git archive HEAD | tar -x -C "$work"
identity="$work/Sources/RaceCore/AppIdentity.swift"
if [ -n "$test_copy" ]; then
    sed -i '' -e 's/\(displayName = ".*\)"/\1 Download Test"/' -e 's/\(slug = ".*\)"/\1-download-test"/' \
        -e 's/\(bundleIdentifier = ".*\)"/\1-download-test"/' "$identity"
    [ "$(grep -ci 'download.test"$' "$identity")" = 3 ] || fail "Cannot rename the test copy"
    connectors="$work/Sources/RaceConnectors/RaceConnectors.swift"
    sed -i '' 's/ServiceID.agentServices.compactMap { HookSetup(service: $0) }/[]/' "$connectors"
    if grep -q "HookSetup(" "$connectors" || ! grep -qx ' *\[\]' "$connectors"; then
        fail "The test copy could still connect agents"
    fi
fi

# Never with a personal certificate: it would show that person's name, and other
# Macs block the download just the same.
app="$work/$(env -u SIGN_WITH RELEASE=1 VERSION="$version" "$work/scripts/build-app.sh" | tee /dev/stderr | tail -1)"

if grep -rqaF "$HOME/" "$app"; then fail "The app names your home folder."; fi

name=$(basename "$app" .app)
file="${name// /-}-$version.zip"
mkdir -p dist
rm -f "dist/$file"
ditto -c -k --keepParent "$app" "dist/$file"

# Look at what people get, and not at what was packed.
mkdir "$work/unpacked"
ditto -x -k "dist/$file" "$work/unpacked"
codesign --verify --deep --strict "$work/unpacked/$name.app" || fail "The app in the zip file is damaged."
for program in "$work/unpacked/$name.app"/Contents/{MacOS,Helpers}/*; do
    # One at a time: some versions of lipo refuse two.
    for machine in arm64 x86_64; do
        lipo "$program" -verify_arch "$machine" || fail "Not for every Mac: $(basename "$program")"
    done
done

sum=$(shasum -a 256 "dist/$file" | cut -d ' ' -f 1)
notes="dist/release-notes-$version.md"
sed -e "s/{version}/$version/g" -e "s/{file}/$file/g" -e "s/{sum}/$sum/g" -e "s/{name}/$name/g" \
    docs/release-notes.md > "$notes"

echo
echo "Made dist/$file and $notes"
if [ -n "$test_copy" ]; then
    echo "This is a test copy. Do not publish it."
    exit
fi
echo "Write in the notes what is new. This then makes a draft that only you can see:"
echo "    gh release create v$version 'dist/$file' --draft --target $(git rev-parse HEAD) --title '$name $version' --notes-file '$notes'"
