#!/bin/bash
# Installs the app, updates it, and checks that settings and connections stay.
# GitHub Actions runs this. It uses the real home folder, so it stops when the
# app or Codex was already used there.
set -euo pipefail
cd "$(dirname "$0")/.."
slug=$(sed -n 's/.*static let slug = "\(.*\)"/\1/p' Sources/RaceCore/AppIdentity.swift)
saved="$HOME/Library/Application Support/$slug"
own="$HOME/.$slug"
hooks="$HOME/.codex/hooks.json"
if pgrep -x "$slug" > /dev/null || [ -e "$saved/settings.json" ] || [ -e "$own/bin" ] || [ -e "$HOME/.codex" ]; then
    echo "The app or Codex is already used on this Mac, so nothing was tried." >&2
    exit 1
fi
root=$(mktemp -d)
lock="${TMPDIR:-/tmp}/$slug-install"
# An older build with another name, which must not be installed.
older="dist/A test $$.app"
finish() {
    pkill -CONT -x "$slug" || true
    pkill -x "$slug" || true
    rm -rf "$root" "$own/bin" "$HOME/.codex" "$older"
    rm -f "$saved/settings.json"
}
trap finish EXIT
fail() { echo "$1" >&2; exit 1; }

# Installs a version, and waits until it answers and its helper can be called.
install() {
    VERSION=$1 ./scripts/install.sh "$root/$2" > "$root/log" 2>&1 || { cat "$root/log" >&2; fail "Version $1 was not installed"; }
    app=$(ls -d "$root/$2"/*.app)
    [ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "$1" ] || fail "It is not version $1"
    for _ in $(seq 100); do
        report=$("$app/Contents/Helpers/$slug-status")
        if ! grep -q "does not answer" <<< "$report" \
            && pgrep -f "$2/$(basename "$app")/Contents/MacOS/$slug" > /dev/null; then return; fi
        sleep 0.2
    done
    fail "Version $1 does not run"
}

mkdir -p "$saved" "$own/bin" "$HOME/.codex" "$older"
echo '{"showsInMenuBar": true, "hasSeenWelcome": true, "parkedCarMinutes": 5}' > "$saved/settings.json"
# What the app writes when Codex is connected, with a link to a copy that is gone.
command="'$own/bin/$slug-helper' --service codex 2>/dev/null || true"
echo "{\"hooks\": {\"Stop\": [{\"hooks\": [{\"type\": \"command\", \"command\": \"$command\"}]}]}}" > "$hooks"
ln -s "/missing/$slug-helper" "$own/bin/$slug-helper"
cp "$saved/settings.json" "$root/settings.json"
cp "$hooks" "$root/hooks.json"

check() {
    cmp "$saved/settings.json" "$root/settings.json" || fail "The settings changed: $1"
    cmp "$hooks" "$root/hooks.json" || fail "The hooks changed, so Codex would ask for approval again: $1"
    [ "$own/bin/$slug-helper" -ef "$app/Contents/Helpers/$slug-helper" ] \
        || fail "The hooks do not reach the new app: $1"
    # Called like Codex does, with an event that the app does not know.
    echo '{}' | "$own/bin/$slug-helper" --service codex || fail "The helper does not run: $1"
}
install 0.0.1 one
check "first install"
install 0.0.2 one
check "update"
[ "$(ls -A "$root/one")" = "$(basename "$app")" ] || fail "Something was left beside the app"
# Someone else's file, at the place that an earlier installer used for itself.
mkdir -p "$root/two/.$(basename "$app").new"
echo keep > "$root/two/.$(basename "$app").new/file"
install 0.0.3 two
check "moved to another folder"

# Tries to install 0.0.4, which must fail and leave 0.0.3 and all else as it is.
find "$root/two" | sort > "$root/files"
refuses() {
    if VERSION=0.0.4 ./scripts/install.sh "$root/two" > "$root/log" 2>&1; then fail "It installed although $1"; fi
    grep -q "$2" "$root/log" || { cat "$root/log" >&2; fail "It stopped for another reason than that $1"; }
    find "$root/two" | sort | cmp - "$root/files" || fail "The folder changed although $1"
    [ "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = 0.0.3 ] \
        || fail "The version changed although $1"
}
mkdir "$lock"
refuses "another install is running" "Another install"
rmdir "$lock"

# A stopped process ends only once it goes on.
pkill -STOP -x "$slug"
refuses "the open app does not quit" "does not quit"
pkill -CONT -x "$slug"
for _ in $(seq 100); do
    pgrep -x "$slug" > /dev/null || break
    sleep 0.1
done

# Everything works except the last step.
mkdir "$root/bin"
cat > "$root/bin/mv" <<'END'
#!/bin/bash
case "$1" in */new) echo "No room" >&2; exit 1 ;; esac
exec /bin/mv "$@"
END
chmod +x "$root/bin/mv"
PATH="$root/bin:$PATH" refuses "the last step failed" "could not be put in place"
install 0.0.4 two
check "after failures"

# Never replaces an app that is not ours.
other="$root/three/$(basename "$app")"
mkdir -p "$other/Contents"
plutil -create xml1 "$other/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string com.example.other "$other/Contents/Info.plist"
if ./scripts/install.sh "$root/three" > /dev/null 2>&1; then fail "It replaced another app"; fi
[ -e "$other/Contents/Info.plist" ] || fail "The other app is gone"
echo "Installing and updating keep the settings and the connections"
