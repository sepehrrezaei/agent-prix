# Installing Agent Prix

You need a Mac with macOS 14 or newer. There are two ways, and both are free.

| | Download the app | Build it yourself |
|---|---|---|
| You need | Nothing else | Xcode 26 or newer, free in the App Store |
| Warning from your Mac | Yes, once for each version | No |
| To update | Download the new version | One command |

**Why the download gives a warning:** Apple checks apps only for developers who pay for a membership, and this app has none. So your Mac cannot tell who made it or whether it is safe. Open it only if you trust this project. If you don't want to decide that, read the code and build it yourself.

## Download the app

1. **Download** the file that ends in `.zip` from the [latest release](https://github.com/sepehrrezaei/agent-prix/releases/latest). You can [check that it arrived unchanged](#check-the-file) before you go on. If it is still a zip file in your Downloads folder, double-click it.
2. **Drag Agent Prix to your Applications folder** before you open it. From the Downloads folder, your Mac runs it from a temporary place, and your agents lose the connection to it.
3. **Open it.** Your Mac says "Agent Prix" Not Opened, because Apple could not verify it. Choose **Done**. **Don't choose "Move to Trash",** although that is the blue button. On an older macOS, the other button can be OK or Cancel.
4. **Allow it:** open System Settings, choose Privacy & Security and scroll down to Security. Beside the line about Agent Prix, choose **Open Anyway**. The button is there for [about an hour](https://support.apple.com/guide/mac-help/mh40616/mac) after step 3.
5. **Confirm.** Your Mac asks once more whether you want to open it. "Move to Trash" is the blue button here too, so choose **Open Anyway** below it. If it asks for your password or Touch ID, give it.

After that, it opens like any other app. It has no window in the Dock: look for its icon in the menu bar.

**If there is no "Open Anyway":** open the app again and look right after that. On a Mac from your work or school, the administrator can have turned this off. Then build the app yourself, if you are allowed to. Don't turn off the check for all apps, as some websites advise. That also lets harmful apps through.

These steps were tried on macOS 27.2. On an older macOS, the words can differ.

**To update:** quit Agent Prix, and do the same steps with the new version. Choose "Replace" when Finder asks. Your settings and connected agents stay. The app does not look for new versions by itself.

### Check the file

Before step 2, run this in Terminal and compare the result with the number on the release page:

```bash
shasum -a 256 ~/Downloads/Agent-Prix-*.zip
```

It shows that the file arrived unchanged, and not that the app is safe.

**If Terminal says "No such file",** Safari has unpacked the file and moved the zip to the Trash. In Safari's settings, under General, switch off "Open safe files after downloading". Then download it again.

## Build it yourself

1. Install Xcode from the App Store and open it once.
2. In Terminal, run:

   ```bash
   git clone https://github.com/sepehrrezaei/agent-prix.git
   cd agent-prix
   ./scripts/install.sh
   ```

This builds the app, puts it in your Applications folder and opens it. The first time takes a few minutes. If you may not change that folder, add another one: `./scripts/install.sh ~/Applications`.

**To update,** run `git pull` and `./scripts/install.sh` in the same folder. Your settings and connected agents stay.

**If the build fails** although Xcode is installed, Terminal may still use older tools. This makes it use Xcode: `sudo xcode-select -s /Applications/Xcode.app`.

### Sign it with your own Apple Account

You can skip this. Without it, the app works on your Mac too. Signing with your account tells your Mac that each new build is the same app, so what you allowed is more likely to stay allowed after an update. A free Apple Account is enough.

1. In Xcode, open Settings, then Accounts, and add your Apple Account.
2. Select your account, choose **Manage Certificates**, then **+** and **Apple Development**.
3. Install the app like this, also when you update:

   ```bash
   SIGN_WITH="Apple Development" ./scripts/install.sh
   ```

If your Mac asks whether `codesign` may use your key, enter your Mac's password and choose "Always Allow". If it says that the name is ambiguous, you have more than one certificate. `security find-identity -v -p codesigning` lists them. Use the long code in front of one of them instead of `Apple Development`.

**Keep this copy for yourself.** It holds the name of your certificate, which can include your email address. Other Macs would still block it.

## Connect your agents

Open the app from the menu bar and choose "Connect my agents". You don't sign in to Agent Prix. It uses the Claude Code, Codex and Antigravity that are already on your Mac, with the accounts you use there. The [README](../README.md#what-it-changes-on-your-mac) says which files it changes.

## Remove it

Choose "Remove connections" in Settings, under Teams. Then quit the app and delete it. The [README](../README.md#what-it-changes-on-your-mac) names the two folders that are left.
