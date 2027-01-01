# Making a release

## One-time setup

Use a Mac with Xcode 26 or newer. Install a Developer ID Application certificate with its private key through Xcode for your Apple Developer team. Its certificate name will be public. Check with `security find-identity -v -p codesigning`. Store the notarization credentials interactively in Keychain.

```bash
xcrun notarytool store-credentials agent-prix
```

Keep keys and passwords out of Git and shell history. Set `NOTARY_PROFILE` if you chose a different profile.

## Ship the app

1. Use a clean, pushed main checkout. Pick an unused version. Leave v1.0.0 intact. Replace the sample team ID below.

   ```bash
   APPLE_TEAM_ID=ABCDEFGHIJ ./scripts/build-release.sh 1.0.1
   ```

2. Wait for success. The script signs both helpers and the universal app with hardened runtime and secure timestamps, submits a ZIP to Apple, staples the accepted ticket to the app, and repacks it. It verifies the extracted app with codesign, lipo, stapler and Gatekeeper. If rejected, inspect `xcrun notarytool log SUBMISSION_ID --keychain-profile agent-prix`. Never publish leftovers from a failed run.
3. Edit the generated release notes, run the printed draft command, then download and test the draft on a clean Mac. Check the SHA-256, first launch, hook connections and upgrade from the previous version. Stop if Gatekeeper blocks launch.
4. Publish the tested draft. Before announcing it, verify the hosted ZIP and cask below.

## Homebrew tap

Create the public GitHub repository `sepehrrezaei/homebrew-tap` once. Copy the generated `dist/Casks/agent-prix.rb` to `Casks/agent-prix.rb` there and commit and push it. The checksum covers the final stapled ZIP. Never point it at the original unnotarized release.

On a clean Mac without an existing copy, run the following.

```bash
brew tap sepehrrezaei/tap
brew fetch --cask sepehrrezaei/tap/agent-prix
brew install --cask sepehrrezaei/tap/agent-prix
spctl --assess --type execute --verbose "/Applications/Agent Prix.app"
```

Launch the app and check agent connections. Verify `brew upgrade --cask sepehrrezaei/tap/agent-prix` on subsequent releases. Only after a successful install, add the install command to the README and update the [install guide](installing.md) for the new version. Keep older download warnings scoped to v1.0.0.

## Try the download

```bash
./scripts/build-release.sh 1.0.0 --test
```

This makes a copy called "Agent Prix Download Test", with its own settings. It can run beside the real app, and it cannot connect agents, so it leaves their settings files alone. Never publish it. A Mac blocks only a file that came from a browser or a chat, so download it from a draft release.

To remove it, quit it and delete the app and these two folders: `~/Library/Application Support/agent-prix-download-test` and `~/.agent-prix-download-test`.

## Tests of the installer

- `scripts/test-install.sh` installs a version, updates it, and moves the app to another folder. It uses the real home folder, so it is meant for GitHub Actions.
- `scripts/test-install-files.sh` is safe on a Mac in use. It checks how files are placed, replaced and put back after a failure, inside a throwaway folder. It never starts the app.

**Not tested since the last changes to the installer:** that the real app quits and starts again during an update, and that the settings and connected agents still work after it. Run `scripts/test-install.sh` as soon as GitHub starts checks again.
