#!/bin/bash
# Checks that try-app.sh leaves nothing behind when it fails, with small
# scripts in the place of the app. GitHub Actions runs this.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export HOME="$root/home"
contents="$root/dist/Sample.app/Contents"
mkdir -p "$HOME" "$root/scripts" "$contents/MacOS" "$contents/Helpers"
cp "$here/try-app.sh" "$root/scripts/"

cat > "$contents/MacOS/sample" <<'APP'
#!/bin/bash
echo $$ > "$HOME/app-id"
[ ! -e "$HOME/app-fails" ] || exit 1
while :; do sleep 0.1; done
APP
# Answers "not there" first, and fails when it is asked about the running app.
cat > "$contents/Helpers/sample-status" <<'STATUS'
#!/bin/bash
[ -e "$HOME/asked" ] && exit 1
touch "$HOME/asked"
echo "Sample does not answer"
STATUS
chmod +x "$contents/MacOS/sample" "$contents/Helpers/sample-status"

try_and_fail() {
    rm -f "$HOME/asked" "$HOME/app-id"
    if "$root/scripts/try-app.sh" 2> "$root/errors"; then
        echo "try-app.sh did not notice: $1" >&2
        exit 1
    fi
    # Without this file it stopped before it tried the app.
    [ -e "$HOME/app-id" ] || { echo "The app was not tried: $1" >&2; cat "$root/errors" >&2; exit 1; }
    if kill -0 "$(cat "$HOME/app-id")" 2>/dev/null; then echo "The app still runs: $1" >&2; exit 1; fi
    if [ -e "$HOME/Library/Application Support/sample/settings.json" ]; then
        echo "The settings are still there: $1" >&2
        exit 1
    fi
}
try_and_fail "the status command fails"
try_and_fail "the same again, which needs a clean start"
touch "$HOME/app-fails"
try_and_fail "the app ends by itself"
echo "try-app.sh leaves nothing behind"
