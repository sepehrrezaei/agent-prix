#!/bin/bash
# Builds the menu bar app into dist/. The name comes from AppIdentity.swift.
# VERSION=1.2.3 in front of the command gives it another version.
set -euo pipefail
cd "$(dirname "$0")/.."
version=${VERSION:-0.1.0}

identity() {
    sed -n "s/.*static let $1 = \"\(.*\)\"/\1/p" Sources/RaceCore/AppIdentity.swift
}
name=$(identity displayName)
slug=$(identity slug)
bundle_id=$(identity bundleIdentifier)
if [ -z "$name" ] || [ -z "$slug" ] || [ -z "$bundle_id" ]; then
    echo "Could not read the app name from AppIdentity.swift" >&2
    exit 1
fi

swift build -c release
bin=$(swift build -c release --show-bin-path)
app="dist/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$bin/RaceApp" "$app/Contents/MacOS/$slug"
cp "$bin/RaceHelper" "$app/Contents/Helpers/$slug-helper"
cp "$bin/RaceStatus" "$app/Contents/Helpers/$slug-status"
# The service icons. ServiceIcon.swift looks for them here.
cp -R "$bin/Race_RaceScreens.bundle" "$app/Contents/Resources/"

plist="$app/Contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleName -string "$name" "$plist"
plutil -insert CFBundleDisplayName -string "$name" "$plist"
plutil -insert CFBundleIdentifier -string "$bundle_id" "$plist"
plutil -insert CFBundleExecutable -string "$slug" "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleShortVersionString -string "$version" "$plist"
plutil -insert CFBundleVersion -string "$version" "$plist"
plutil -insert LSMinimumSystemVersion -string 14.0 "$plist"
# Lets the app ask model servers on this Mac, which have no https.
plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking": true}' "$plist"
# Menu bar only: no Dock icon.
plutil -insert LSUIElement -bool true "$plist"

# Signed for this Mac only. Signing for other Macs is F3 (#33), see docs/installing.md.
codesign --force --sign - "$app/Contents/Helpers/$slug-helper"
codesign --force --sign - "$app/Contents/Helpers/$slug-status"
codesign --force --sign - "$app"
echo "$app"
