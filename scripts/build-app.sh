#!/bin/bash
# Builds the menu bar app into dist/. The name comes from AppIdentity.swift.
# VERSION=1.2.3 in front of the command gives it another version.
# SIGN_WITH="Apple Development" signs it with your own certificate, see
# docs/installing.md. RELEASE=1 makes it for all Macs, see build-release.sh.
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

machines=$(uname -m)
if [ -n "${RELEASE:-}" ]; then machines="arm64 x86_64"; fi
app="dist/$name.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
programs=("$app/Contents/MacOS/$slug" "$app/Contents/Helpers/$slug-helper" "$app/Contents/Helpers/$slug-status")
for machine in $machines; do
    swift build -c release --arch "$machine"
    bin=$(swift build -c release --arch "$machine" --show-bin-path)
    cp "$bin/RaceApp" "${programs[0]}-$machine"
    cp "$bin/RaceHelper" "${programs[1]}-$machine"
    cp "$bin/RaceStatus" "${programs[2]}-$machine"
done
# One program that holds the version for each kind of processor.
for program in "${programs[@]}"; do
    lipo -create "$program"-* -output "$program"
    rm "$program"-*
    # The notes for debugging name the folders of the Mac that built it.
    if [ -n "${RELEASE:-}" ]; then strip -S "$program"; fi
done
# The font. Saira.swift looks for it here.
cp -R "$bin/Race_RaceScreens.bundle" "$app/Contents/Resources/"
# For Finder and notifications. Drawn in Icon/AppIcon.svg, and simpler in
# AppIcon-32.svg for 32 pixels. After a change, save them from a browser as PNG
# files with a clear background, in a folder AppIcon.iconset with Apple's file
# names, and run iconutil -c icns on it. Leave out icon_16x16.png and
# icon_32x32.png: with them, macOS 27 draws a grey frame around the icon on
# screens that are not Retina.
cp Icon/AppIcon.icns "$app/Contents/Resources/"
# The licences of the reused code ask for their text in every copy.
cp LICENSE CREDITS.md "$app/Contents/Resources/"

plist="$app/Contents/Info.plist"
plutil -create xml1 "$plist"
plutil -insert CFBundleName -string "$name" "$plist"
plutil -insert CFBundleDisplayName -string "$name" "$plist"
plutil -insert CFBundleIdentifier -string "$bundle_id" "$plist"
plutil -insert CFBundleExecutable -string "$slug" "$plist"
plutil -insert CFBundleIconFile -string AppIcon "$plist"
plutil -insert CFBundlePackageType -string APPL "$plist"
plutil -insert CFBundleShortVersionString -string "$version" "$plist"
plutil -insert CFBundleVersion -string "$version" "$plist"
plutil -insert LSMinimumSystemVersion -string 14.0 "$plist"
# Lets the app ask model servers on this Mac, which have no https.
plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking": true}' "$plist"
# Menu bar only: no Dock icon.
plutil -insert LSUIElement -bool true "$plist"

# Without a certificate ("-") nobody vouches for the app, so another Mac blocks
# a downloaded copy at first. docs/installing.md says how to open it.
for program in "${programs[1]}" "${programs[2]}" "$app"; do
    codesign --force --sign "${SIGN_WITH:--}" "$program"
done
echo "$app"
