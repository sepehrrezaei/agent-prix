#!/bin/bash
# Exercise release gates with fake Apple tools. No credentials or uploads.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp"/{scripts,docs,bin}
cp scripts/{build-release,render-cask}.sh "$tmp/scripts"
cp docs/release-notes.md "$tmp/docs"
cd "$tmp"
cat > scripts/build-app.sh <<'BUILD'
#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
app="dist/Agent Prix.app"
mkdir -p "$app/Contents/"{MacOS,Helpers}
touch "$app/Contents/MacOS/app" "$app/Contents/Helpers/"{helper,status}
echo "$app"
BUILD
cat > bin/mock <<'MOCK'
#!/bin/bash
set -eu
case "$(basename "$0")" in
    security) printf '1) %040d "Developer ID Application: Example (TEST000000)"\n' 0 ;;
    xcrun)
        case "$1 $2" in
            "notarytool history") ;;
            "notarytool submit") echo "{ id = example; status = $RESULT; }" ;;
            "stapler staple") touch "$3/ticket" ;;
            "stapler validate") test -f "$3/ticket" ;;
            *) exit 1 ;;
        esac ;;
    spctl) test "$GATE" = allow ;;
    codesign|lipo) ;;
esac
MOCK
chmod +x scripts/build-app.sh bin/mock
for tool in security xcrun codesign spctl lipo; do ln -s mock "bin/$tool"; done
echo dist/ > .gitignore
git init -q
git add .
git -c user.name=Example -c user.email=test@example.org -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -qm fixture
export PATH="$tmp/bin:$PATH" APPLE_TEAM_ID=TEST000000
for tool in security xcrun codesign spctl lipo; do test "$(command -v "$tool")" = "$tmp/bin/$tool"; done
run_release() { scripts/build-release.sh 1.2.3; }
if RESULT=Invalid GATE=allow run_release; then exit 1; fi
test ! -e dist/Casks/agent-prix.rb
if RESULT=Accepted GATE=deny run_release; then exit 1; fi
test ! -e dist/Casks/agent-prix.rb
RESULT=Accepted GATE=allow run_release
sum=$(shasum -a 256 dist/Agent-Prix-1.2.3.zip | cut -d ' ' -f 1)
grep -Fq "sha256 \"$sum\"" dist/Casks/agent-prix.rb
grep -Fq "$sum" dist/release-notes-1.2.3.md
