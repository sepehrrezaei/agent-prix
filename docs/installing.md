# Installing and updating

Today people build the app from the code, with `./scripts/install.sh`. A normal download needs decisions from Sepehr first (issue #33).

## What works now

- One command builds the app, puts it in the Applications folder and opens it. The same command updates it.
- An update keeps the settings and the connected agents. The hooks call a fixed place, `~/.agent-prix/bin/agent-prix-helper`, so their text stays the same and Codex does not ask for approval again.
- `scripts/test-install.sh` checks this whenever GitHub runs the checks: it installs a version, updates it, and moves the app to another folder. It uses the real home folder, so it is meant for GitHub Actions.
- `scripts/test-install-files.sh` is safe on a Mac in use. It checks how files are placed, replaced and put back after a failure, inside a throwaway folder that it cannot write outside of. It never starts the app.

**Not tested since the last changes to the installer:** that the real app quits and starts again during an update, and that the settings and connected agents still work after it. GitHub has started no checks since 27 December 2026. The first version of the installer passed `scripts/test-install.sh`. The later changes are about how files are put in place and how the script waits for the app to quit. Run that test again as soon as GitHub starts checks.

## What a download needs

An app that is built on one Mac and downloaded on another gets a security warning, unless Apple has checked it ("notarized"). That check needs a paid [Apple Developer Program](https://developer.apple.com/programs/) membership, 99 US dollars a year.

| Way | Cost | What people get |
|---|---|---|
| Stay with building from the code | Nothing | They need Xcode. No warning. Updates by hand |
| Notarized download | 99 US dollars a year | A normal download, a Homebrew install and automatic updates |

**Recommended:** stay with building from the code until a few people have asked for the app, and then pay for the membership. A download without Apple's check is not worth offering: Homebrew [turns off apps that fail this check](https://brew.sh/2025/11/12/homebrew-5.0.0) in its official list from September 2026, and people would have to switch off a warning by hand.

## Steps after Sepehr chooses the notarized download

Sepehr has to do these, because they need the account, a payment or a private key:

- [ ] Join the Apple Developer Program, and make a "Developer ID Application" certificate
- [ ] Run Sparkle's [`generate_keys`](https://sparkle-project.github.io/documentation/) once. The private key stays in the keychain and is never put in the repository
- [ ] Add the certificate, the key and a notarization login as secrets of the repository
- [ ] Make the repository public (issue #32), because downloads from a private one need a login

Then these can be built:

- [ ] Sign with the certificate and send the app to Apple's check, in `scripts/build-app.sh`
- [ ] Build for Apple and Intel processors
- [ ] A GitHub Actions run that publishes a release for a version tag
- [ ] [Sparkle](https://sparkle-project.org/) in the app. It asks people before it looks for updates by itself, and this will be the app's first contact with the internet, so the README and the first window must say so
- [ ] A Homebrew list of our own. The [official one](https://docs.brew.sh/Acceptable-Casks) also asks that an app is already well known
