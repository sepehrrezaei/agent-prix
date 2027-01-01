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
[ "$#" -le 2 ] || fail "Too many arguments"
version=${1:-}
test_copy=${2:-}
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Say which version, like this: scripts/build-release.sh 1.0.0"
[ -z "$test_copy" ] || [ "$test_copy" = --test ] || fail "Unknown option: $test_copy"
[ -z "$(git status --porcelain)" ] || fail "Commit your changes first. A release holds only what is committed."

if [ -z "$test_copy" ]; then
    team=${APPLE_TEAM_ID:-}
    profile=${NOTARY_PROFILE:-agent-prix}
    [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || fail "Set APPLE_TEAM_ID to your ten-character team ID."
    cert=$(security find-identity -v -p codesigning | awk -v team="($team)" '
        /"Developer ID Application: / && index($0, team) { print $2; exit }')
    [[ "$cert" =~ ^[A-Fa-f0-9]{40}$ ]] || fail "Install a Developer ID Application certificate and private key for this team."
    xcrun notarytool history --keychain-profile "$profile" >/dev/null
fi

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
    sed -i '' 's/ServiceID.agentServices.compactMap { HookSetup(service: $0, environment: environment) }/[]/' "$connectors"
    if grep -q "HookSetup(" "$connectors" || ! grep -qx ' *return \[\]' "$connectors"; then
        fail "The test copy could still connect agents"
    fi
fi

# Start ad hoc even if the developer uses SIGN_WITH for local installs.
env -u SIGN_WITH RELEASE=1 VERSION="$version" "$work/scripts/build-app.sh" | tee "$work/build.log"
app="$work/$(tail -1 "$work/build.log")"

if grep -rqaF "$HOME/" "$app"; then fail "The app names your home folder."; fi

name=$(basename "$app" .app)
file="${name// /-}-$version.zip"
if [ -z "$test_copy" ]; then
    for target in "$app"/Contents/Helpers/* "$app"; do
        codesign --force --options runtime --timestamp --sign "$cert" "$target"
    done
    codesign --verify --deep --strict "$app"
    ditto -c -k --keepParent "$app" "$work/submission.zip"
    xcrun notarytool submit "$work/submission.zip" --keychain-profile "$profile" \
        --wait --output-format plist > "$work/result.plist"
    echo "Submission $(plutil -extract id raw "$work/result.plist")"
    [ "$(plutil -extract status raw "$work/result.plist")" = Accepted ] || fail "Apple did not accept the app. Check the submission log."
    xcrun stapler staple "$app"
fi
ditto -c -k --keepParent "$app" "$work/$file"

# Look at what people get, and not at what was packed.
mkdir "$work/unpacked"
ditto -x -k "$work/$file" "$work/unpacked"
codesign --verify --deep --strict "$work/unpacked/$name.app" || fail "The app in the zip file is damaged."
for program in "$work/unpacked/$name.app"/Contents/{MacOS,Helpers}/*; do
    # One at a time: some versions of lipo refuse two.
    for machine in arm64 x86_64; do
        lipo "$program" -verify_arch "$machine" || fail "Not for every Mac: $(basename "$program")"
    done
done

if [ -z "$test_copy" ]; then
    xcrun stapler validate "$work/unpacked/$name.app"
    spctl --assess --type execute --verbose "$work/unpacked/$name.app"
fi
mkdir -p dist
mv "$work/$file" "dist/$file"
if [ -n "$test_copy" ]; then
    echo "Made dist/$file for testing only. Do not publish it."
    exit 0
fi
sum=$(shasum -a 256 "dist/$file" | cut -d ' ' -f 1)
notes="dist/release-notes-$version.md"
sed -e "s/{version}/$version/g" -e "s/{file}/$file/g" -e "s/{sum}/$sum/g" -e "s/{name}/$name/g" \
    docs/release-notes.md > "$notes"

echo
echo "Made dist/$file and $notes"
mkdir -p dist/Casks
scripts/render-cask.sh "$version" "$sum" > dist/Casks/agent-prix.rb
echo "Prepared dist/Casks/agent-prix.rb for the tap"
echo "Write in the notes what is new. This then makes a draft that only you can see:"
echo "    gh release create v$version 'dist/$file' --draft --target $(git rev-parse HEAD) --title '$name $version' --notes-file '$notes'"
