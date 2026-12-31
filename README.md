# Agent Prix

A Mac menu bar app that shows every running coding agent as a race car, and what is left on each subscription as fuel. It only watches the work you already do.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pictures/race-dark.gif">
  <img src="docs/pictures/race-light.gif" width="380" alt="The panel of the demo race. A Codex car waits for an answer, two Claude Code cars and an Antigravity car drive. Below them is the fuel that is left for each service.">
</picture>

*The demo race, faster than in real life.*

**Not finished yet:** the app was tested with recordings of real agents, but nobody has used it for a working day.

## What it shows

- **A car for each agent.** The more minutes it worked today, the further ahead it is.
- **What it is doing:** working, your turn, finished, out of fuel, no signal or parked. A car that waits for you goes to the top.
- **Fuel for each subscription.** The bar shows what is left, and it turns red when that is low. You also see when it refuels.
- **A notification** when an agent waits for you, or when fuel is low or empty. You choose which ones in Settings.

A number that a service does not report shows as "Unknown". The app never guesses. A service that was never used on your Mac has no row.

You can switch from the calm look to a painted race track in Settings:

<img src="docs/pictures/colourful.png" width="400" alt="The same demo race in the colourful look, with a sky, hills and a painted track.">

If you open Agent Prix mid-session, it checks once for your running command-line programs named `claude`, `codex` or `agy`, including versioned Claude Code installations. It reads no command arguments or environment variables for this check. Each visible, fully connected service it finds gets one stationary car marked “Activity unknown”. A background process can appear here too. Codex can keep a process running after its windows close, so its car may stay visible. The hint disappears when those processes exit or a session car appears. Only session events tell us what an agent is doing. Programs running under another name can be missed.

## Try it without any agent

You need a Mac with macOS 14 or newer, and Xcode 26 or newer. In Terminal, run:

```bash
git clone https://github.com/sepehrrezaei/agent-prix.git
cd agent-prix
swift run RaceApp --demo --open-panel
```

The first start takes a few minutes to build. A made-up race opens from the menu bar. It reads and changes nothing of your agents, and cannot connect them. For that, install the app. Press Control and C in Terminal to stop it. Add `--colourful` for the painted track.

## Install

There are two ways, and [the guide](docs/installing.md) has all steps.

**Download it.** Take the zip file from the [latest release](https://github.com/sepehrrezaei/agent-prix/releases/latest) and drag the app to your Applications folder. Your Mac blocks it the first time, because Apple has not checked it. [The guide](docs/installing.md#download-the-app) says how to allow it.

**Build it yourself,** with Xcode 26 or newer and without that warning:

```bash
git clone https://github.com/sepehrrezaei/agent-prix.git
cd agent-prix
./scripts/install.sh
```

If you have the code already, only the last line is needed. To update, run `git pull` and `./scripts/install.sh` again.

Then choose "Connect my agents". You sign in nowhere: the app uses the agents on your Mac, with the accounts you already use there. An update keeps your settings and connections.

## What works

| | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Working and finished | Yes | Yes | Yes |
| Your turn | Yes, but only tested against its documentation | Yes | Only when the agent itself asks something. It does not report that it waits for permission |
| Cancelled | Only when its session ends too. Otherwise the car drives until it is quiet for ten minutes | Yes | **No**, the car drives until it is quiet for ten minutes |
| Helpers (sub-agents) | Yes | Yes | Yes |
| Limits | 5-hour and weekly, while Claude Code runs in a terminal | All that Codex reports | For each group of models |
| In the terminal | Tested with recordings | Tested with recordings | Tested with recordings |
| In desktop apps and editors | Not tested | Not tested | Not tested |

Local models from Ollama, LM Studio and llama.cpp can be added in Settings. They have no fuel limit. This was not tested with a real model yet.

### What it cannot show

- **Claude's separate weekly limit for one model.** Claude Code's [status line](https://code.claude.com/docs/en/statusline) reports only the 5-hour limit and the total weekly limit.
- **Agents that run in the cloud or on another computer.** The app only sees this Mac.
- **A local model at an unusual address.** Claude Code then counts as using your Claude subscription. Only Ollama and LM Studio at their usual addresses are recognised.
- **Settings folders set in only one terminal session.** When launched from Finder, Agent Prix checks your login shell for exported `CLAUDE_CONFIG_DIR` and `CODEX_HOME` paths. Restart Agent Prix after changing them. If the shell does not answer within five seconds, the app retries automatically. You can watch the race while connection setup waits for the correct folders.

Which event means what is in [docs/recorded-events.md](docs/recorded-events.md).

## What it changes on your Mac

Nothing, until you connect an agent. The window names the files first, and "See changes" shows the lines to add, hiding your own status line command. Before that, you can save a backup that only your password opens. Then the app adds its lines to:

| Service | File |
|---|---|
| Claude Code | `~/.claude/settings.json`: hooks, and a status line that keeps your own |
| Codex | `~/.codex/hooks.json`. Codex asks you to approve them once, at its next start. The app shows you how |
| Antigravity | `~/.gemini/config/hooks.json` |

The hooks call a small helper. It ends within a second and never stops an agent, even when the app is closed or deleted.

The app keeps its own files in two folders:

- `~/Library/Application Support/agent-prix`: your settings, how long each agent worked today, which limits you were told about, and in `connections` where the app's own lines are. That holds nothing of your settings.
- `~/.agent-prix`: the link to the helper, and the connection between the helper and the app.

**The app changes only its own lines.** Every other byte of your settings file stays, also spaces. Before it writes, it checks that taking its lines out gives exactly the file you had. If not, it changes nothing.

**The backup is for you, in case something still goes wrong.** You choose a password and a place. It is an encrypted disk image (AES-256) with restore instructions and full copies of the existing files listed before you connect. For Codex this includes both `hooks.json` and `config.toml`, which can contain hook approvals and other settings. Missing files are recorded as absent. It has a password because settings files can hold keys. To restore a file, choose "Restore from backup" in Settings, under Teams. It shows each file first, writes only to the files that the app knows on this Mac, and offers a new backup of today's files. Or double-click the backup in Finder and follow the "Read me", without this app. The app keeps neither the password nor the file, so if you forget the password, nobody can open the backup. If Agent Prix created a settings file, restoring in the app deletes that file again. If there is something else in it by then, only the lines of Agent Prix go.

**Copies from an older version** are in `backups` and have no password. Settings, under Teams, offers to protect or delete them. Don't share them or add them to a bug report.

**You can also add the lines yourself.** Choose "Add the lines myself". The window shows which text goes where, and "Check" says what is still missing or wrong. The app then only reads your settings files, and notes in its own folder which ones they are. "Remove connections" works for these lines too.

**To take the lines out again:** choose "Remove connections" in Settings, under Teams. The app takes out only what it added, and the approvals that Codex saved for its hooks in `~/.codex/config.toml`. Your own settings stay, also what you changed after connecting. If you have your own Codex hook after one of ours, its place in the file changes, so Codex can ask you to approve it again.

**To remove everything:** choose "Remove connections" in Settings, quit the app, and delete it and these two folders.

## Privacy

- Agent Prix has no account and sends no statistics. It stores settings and daily activity totals on this Mac.
- It never looks for passwords or logins, and does not open the places where the agents keep them. To connect an agent, it reads that agent's settings file as a whole, with everything in it. It keeps no copy, and your own backup has a password.
- The agents hand some conversation text to the helper with their news. The helper drops it at once: it is not saved, not shown and not passed on to the app. The app can display the session title and project folder. Notifications can show the folder name. Hide notification previews when sharing your screen and use the demo for screenshots.
- For the limits of an agent that you connected, it asks the `codex` and `agy` commands on your Mac. They ask their own service, with your login. The status command for developers asks both when the app is closed, also if they are not connected.
- It contacts a local model server only after you add it, and only at an address on this Mac.

## For developers

Build everything and run the tests:

```bash
./scripts/check.sh
```

Click through the whole app and check what it shows, with made-up agents:

```bash
./scripts/e2e.sh
```

- **The first time**, allow the app that you type this in, such as Terminal, in System Settings, Privacy & Security, Accessibility. Then quit it and open it again. The Mac lets a program press the buttons of another one only with this permission.
- **While it runs**, leave the pointer and the keyboard alone.

What else it needs and covers is in [docs/end-to-end-tests.md](docs/end-to-end-tests.md).

See every agent and limit in Terminal, while the app runs:

```bash
swift run RaceStatus --watch
```

A name after `--demo` picks another situation: `nine-agents`, `every-state`, `every-tank`, `empty-tank`, `no-agents`, `six-driving` or `six-standing`.

- `scripts/build-app.sh` only builds the app, into `dist/`.
- `scripts/build-release.sh` makes the download for a release. See [docs/making-a-release.md](docs/making-a-release.md).
- `scripts/record-demo.sh` draws the pictures above again.
- `scripts/measure-cpu.sh` measures how much of the processor the app uses. The results are in [docs/processor-use.md](docs/processor-use.md).
- [docs/test-coverage.md](docs/test-coverage.md) lists what is tested and what is not.

### Where things are

| Folder | What it holds |
|---|---|
| `Sources/RaceCore` | Shared types, rules and state. No screen code |
| `Sources/RaceConnectors` | One connector per service |
| `Sources/RaceScreens` | Everything you see |
| `Sources/RaceApp` | The menu bar app, which joins the parts above |
| `Sources/RaceHelper` | The small command that agent hooks call |
| `Sources/RaceStatus` | A command that prints every agent and limit |

The app's name is set only in `Sources/RaceCore/AppIdentity.swift`.

## Contributing

[Publish local jobs or write a Swift connector](docs/connectors.md) to add a service to the race.

Bug reports and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) says how, and what never to put into a public issue. Report a security problem privately, as [SECURITY.md](SECURITY.md) explains.

## Credits and licence

[MIT](LICENSE). The app reuses parts of AgentPet, nosynotch and CodexBar. [CREDITS.md](CREDITS.md) lists them and the font.

Claude Code, Codex, Antigravity and Ollama belong to their companies, which did not make this app and do not support it. The app shows their names, and not their logos.
