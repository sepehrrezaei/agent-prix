# Making a release

For the person who publishes the app. [installing.md](installing.md) is for the people who use it.

1. Work on `main`, and push everything, because the release points to that commit on GitHub. Choose a version such as 1.0.0. On your Mac, run:

   ```bash
   ./scripts/build-release.sh 1.0.0
   ```

   It makes the zip file and the text for the release page in `dist/`. It publishes nothing. The app runs on Macs with Apple and Intel processors.
2. Write in the text what is new.
3. Run the `gh release create` command that the script shows. It makes a draft that only you can see.
4. Download the file from the draft in a browser, and follow [the guide](installing.md) with it. Then publish the draft on GitHub.

The script stops when something is not committed or when the app names your home folder.

**Never use your own certificate for a release.** `SIGN_WITH` is ignored for that reason. A free certificate shows your name or email address to everyone, and other Macs block the app just the same.

## What the missing certificate means

- **People get a warning for each version,** because their Mac allows only the exact copy that they opened.
- **A Mac can treat an update as another app.** It recognises an app without a certificate only by its exact content. Something that people allowed before, such as notifications or opening at login, can then need their permission again. The app keeps nothing in the keychain, so no password question comes from this. The agents stay connected, because their hooks call a fixed place in the home folder.
- **Homebrew's official list is not possible,** because it [requires Apple's check](https://docs.brew.sh/Acceptable-Casks).

Apple's membership takes the warning away and costs 99 US dollars a year. The app is then signed with a "Developer ID Application" certificate and sent to Apple's check. That is the moment to add updates inside the app, with [Sparkle](https://sparkle-project.org/).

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
