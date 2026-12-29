#!/bin/bash
# Tests scripts/install.sh on a Mac that is in use. The app is built in a
# throwaway folder, and that build may use Swift's caches in the home folder.
# Then the installer runs in the Mac's sandbox, which refuses writing outside the
# throwaway folder, and refuses to stop or open any program. So the app is never
# started here, and scripts/test-install.sh is still needed for that.
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "$1" >&2; exit 1; }
# Each step on its own line: a failed mktemp inside `cd` would give this folder,
# and the cleanup would delete it.
root=$(mktemp -d)
[ -n "$root" ] || fail "There is no throwaway folder"
root=$(cd "$root" && pwd -P)
outside=""
trap 'rm -rf "$root" "$outside"' EXIT
outside=$(mktemp -d)
[ -n "$outside" ] || fail "There is no second throwaway folder"
outside=$(cd "$outside" && pwd -P)
mkdir "$root/bin" "$root/tmp" "$root/source"

# A copy of the code as it is committed, so that dist/ here stays as it is. The
# app is built once, before the sandbox, because the build has its own.
git archive HEAD | tar -x -C "$root/source"
echo "Building the app in $root"
"$root/source/scripts/build-app.sh" > "$root/log" 2>&1 || { cat "$root/log" >&2; fail "The app was not built"; }
app=$(tail -1 "$root/log")
name=$(basename "$app")
mv "$root/source/$app" "$root/built.app"

# Each install gets this app with another version, instead of a new build.
cat > "$root/source/scripts/build-app.sh" <<END
#!/bin/bash
set -euo pipefail
rm -rf "$app"
mkdir -p dist
ditto "$root/built.app" "$app"
plutil -replace CFBundleShortVersionString -string "\$VERSION" "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "$app"
END

# Stand-ins for the commands that stop, find and open the app.
cat > "$root/bin/open" <<END
#!/bin/bash
echo "\$1" > "$root/running"
END
cat > "$root/bin/pgrep" <<END
#!/bin/bash
[ -e "$root/running" ]
END
cat > "$root/bin/pkill" <<END
#!/bin/bash
[ -e "$root/running" ] || exit 1
[ -e "$root/does-not-quit" ] || rm "$root/running"
END
cat > "$root/bin/mv" <<END
#!/bin/bash
if [ -e "$root/last-step-fails" ]; then
    case "\$1" in */new) echo "No room" >&2; exit 1 ;; esac
fi
exec /bin/mv "\$@"
END
chmod +x "$root/bin"/* "$root/source/scripts/build-app.sh"

cat > "$root/rules.sb" <<END
(version 1)
(allow default)
(deny file-write*)
(allow file-write* (subpath "$root") (subpath "/dev/fd")
    (literal "/dev/null") (literal "/dev/stdout") (literal "/dev/stderr") (literal "/dev/tty"))
(deny signal)
(allow signal (target self))
(deny process-exec (literal "/usr/bin/open") (literal "/usr/bin/pkill") (literal "/usr/bin/killall"))
END
inside() { TMPDIR="$root/tmp" PATH="$root/bin:$PATH" sandbox-exec -f "$root/rules.sb" "$@"; }
if inside touch "$outside/file" 2> /dev/null || [ -e "$outside/file" ]; then fail "The sandbox does not work, so nothing was tried"; fi
inside touch "$root/file" || fail "The sandbox refuses the throwaway folder too"

folder="$root/Applications"
place="$folder/$name"
version() { plutil -extract CFBundleShortVersionString raw "$place/Contents/Info.plist"; }
installs() {
    VERSION=$1 inside "$root/source/scripts/install.sh" "$folder" > "$root/log" 2>&1 \
        || { cat "$root/log" >&2; fail "Not installed: $2"; }
    [ "$(version)" = "$1" ] || fail "It is not version $1: $2"
    codesign --verify --deep --strict "$place" || fail "The app is damaged: $2"
    [ "$(cat "$root/running")" = "$place" ] || fail "The new app was not opened: $2"
    [ -z "$(ls -A "$root/tmp")" ] || fail "The lock is still there: $2"
}
# Version 9 must not be installed, and nothing in the folder may change.
refuses() {
    find "$folder" | sort > "$root/before"
    earlier=$(version)
    if VERSION=9 inside "$root/source/scripts/install.sh" "$folder" > "$root/log" 2>&1; then fail "It installed: $2"; fi
    grep -q "$1" "$root/log" || { cat "$root/log" >&2; fail "It stopped for another reason: $2"; }
    find "$folder" | sort | cmp - "$root/before" || fail "The folder changed: $2"
    [ "$(version)" = "$earlier" ] || fail "The version changed: $2"
}

installs 1 "first install"
[ "$(ls -A "$folder")" = "$name" ] || fail "Something was left beside the app"
installs 2 "update while the app is open"
[ "$(ls -A "$folder")" = "$name" ] || fail "Something was left beside the app"

mkdir -p "$root/source/dist/A older name.app" "$folder/.$name.new"
echo keep > "$folder/.$name.new/file"
installs 3 "an older build in dist, and a file of someone else beside the app"
[ "$(cat "$folder/.$name.new/file")" = keep ] || fail "It deleted a file of someone else"
[ ! -e "$folder/A older name.app" ] || fail "It installed the older build"

mkdir "$root/tmp/other"
slug=$(basename "$place"/Contents/MacOS/*)
mv "$root/tmp/other" "$root/tmp/$slug-install"
refuses "Another install" "another install is running"
rmdir "$root/tmp/$slug-install"

touch "$root/does-not-quit"
refuses "does not quit" "the open app does not quit"
rm "$root/does-not-quit"

touch "$root/last-step-fails"
refuses "could not be put in place" "the last step fails"
rm "$root/last-step-fails"
installs 4 "after failures"

plutil -replace CFBundleIdentifier -string com.example.other "$place/Contents/Info.plist"
refuses "is another app" "another app has this name"
[ -z "$(ls -A "$outside")" ] || fail "Something was written outside"
echo "Installing, updating and failing leave everything else as it was. The app was not started."
