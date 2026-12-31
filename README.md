<div align="center">

# 🏁 Agent Prix

**Watch your coding agents race in the Mac menu bar.**

See who’s working, who needs you, and how much fuel you have left across Claude Code, Codex, and Antigravity.

[**Download for Mac**](https://github.com/sepehrrezaei/agent-prix/releases/latest) · [Install guide](docs/installing.md) · [Run the demo](#run-the-demo)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/pictures/race-dark.gif">
  <img src="docs/pictures/race-light.gif" width="400" alt="Codex waits for your reply while two Claude Code cars and one Antigravity car race. Fuel gauges show remaining usage for each service.">
</picture>

*Demo race, sped up. Each car is one session.*

macOS 14+ · Free · [MIT licensed](LICENSE) · No Agent Prix account

</div>

## Which terminal needs you?

You sent Claude Code to fix a test, asked Codex to review a diff, and switched back to your editor. Ten minutes later, you find out Codex spent nine of them waiting for an answer.

Agent Prix moves that car to the top and can send you a notification. You can stay in your editor until it’s your turn.

- **Follow the race.** Cars drive while agents work. The farther a car travels, the more minutes that agent has worked today.
- **Plan your next run.** Fuel gauges show remaining usage and reset times. Get a heads-up when a tank runs low. Missing numbers show up as “Unknown”.
- **Pick your track.** Keep the quiet look or switch to the painted circuit in Settings.

<p align="center">
  <img src="docs/pictures/colourful.png" width="400" alt="The colourful theme puts the cars on a painted track beneath rolling hills and a blue sky.">
</p>

## Get on the grid

1. Download the ZIP from the [latest release](https://github.com/sepehrrezaei/agent-prix/releases/latest), unzip it, and drag **Agent Prix** into **Applications**.
2. Open it from Applications. The download isn’t notarized by Apple, so macOS will warn you. [Verify the download and follow the first-open instructions](docs/installing.md#download-the-app).
3. Click the menu bar icon and choose **Connect my agents**. Review the proposed changes, then start a session. Codex will ask you to approve the hooks on its next launch.

Already running an agent? **Activity unknown** means Agent Prix found a process. The car starts moving when the app receives a session event.

## Run the demo

Try a simulated race with no agent setup. Demo mode leaves your agents and their settings alone. You’ll need Xcode 26 or newer for the source commands below.

```bash
git clone https://github.com/sepehrrezaei/agent-prix.git
cd agent-prix
swift run RaceApp --demo --open-panel
```

The first build can take a few minutes. Add `--colourful` for the painted track. Press **Control-C** to stop the demo.

To install from the same checkout, run `./scripts/install.sh`. [Build and update instructions](docs/installing.md).

## What works

Agent Prix tracks sessions on this Mac. Terminal support has been tested with recordings. Desktop apps, editor integrations, and full-day use still need testing.

| | Claude Code | Codex | Antigravity |
|---|---|---|---|
| Working and finished | Yes | Yes | Yes |
| Your turn | Yes, but only tested against its documentation | Yes | Only when the agent itself asks something. It does not report that it waits for permission |
| Cancelled | Only when its session ends too. Otherwise the car drives until it is quiet for ten minutes | Yes | **No**, the car drives until it is quiet for ten minutes |
| Helpers (sub-agents) | Yes | Yes | Yes |
| Limits | 5-hour and weekly, while Claude Code runs in a terminal | All that Codex reports | For each group of models |

Local models from Ollama, LM Studio and llama.cpp can be added in Settings. They have no fuel limit. This was not tested with a real model yet.

<details>
<summary>Startup detection and known limitations</summary>

If you open Agent Prix mid-session, it checks once for your running command-line programs named `claude`, `codex` or `agy`, including versioned Claude Code installations. It reads no command arguments or environment variables for this check. Each visible, fully connected service it finds gets one stationary car marked “Activity unknown”. A background process can appear here too. Codex can keep a process running after its windows close, so its car may stay visible. The hint disappears when those processes exit or a session car appears. Only session events tell us what an agent is doing. Programs running under another name can be missed.

### What it cannot show

- **Claude's separate weekly limit for one model.** Claude Code's [status line](https://code.claude.com/docs/en/statusline) reports only the 5-hour limit and the total weekly limit.
- **Agents that run in the cloud or on another computer.** The app only sees this Mac.
- **A local model at an unusual address.** Claude Code then counts as using your Claude subscription. Only Ollama and LM Studio at their usual addresses are recognised.
- **Settings folders set in only one terminal session.** When launched from Finder, Agent Prix checks your login shell for exported `CLAUDE_CONFIG_DIR` and `CODEX_HOME` paths. Restart Agent Prix after changing them. If the shell does not answer within five seconds, the app retries automatically. You can watch the race while connection setup waits for the correct folders.

Which event means what is in [docs/recorded-events.md](docs/recorded-events.md).

</details>

## Privacy

- Agent Prix has no account and sends no statistics. It stores settings and daily activity totals on this Mac.
- It never looks for passwords or logins, and does not open the places where the agents keep them. To connect an agent, it reads that agent's settings file as a whole, with everything in it. It keeps no copy, and your own backup has a password.
- The agents hand some conversation text to the helper with their news. The helper drops it at once: it is not saved, not shown and not passed on to the app. The app can display the session title and project folder. Notifications can show the folder name. Hide notification previews when sharing your screen and use the demo for screenshots.
- For the limits of an agent that you connected, it asks the `codex` and `agy` commands on your Mac. They ask their own service, with your login. The status command for developers asks both when the app is closed, also if they are not connected.
- It contacts a local model server only after you add it, and only at an address on this Mac.

## What it changes on your Mac

Before you connect, choose **See changes** to review the hooks. You can make an encrypted backup first. To disconnect, choose **Settings → Teams → Remove connections**.

<details>
<summary>Files, backups, manual setup, and removal</summary>

The preview hides your own status line command. Agent Prix adds hooks to the following files.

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

</details>

## Join the race

[Publish a local job or build a connector](docs/connectors.md) to put your own tools on the track. If a car gets stuck, [tell us what happened](CONTRIBUTING.md). Please keep raw session logs out of public issues and [report security problems privately](SECURITY.md).

<details>
<summary>Developer commands and project layout</summary>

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

</details>

## Credits and licence

[MIT](LICENSE). The app reuses parts of AgentPet, nosynotch and CodexBar. [CREDITS.md](CREDITS.md) lists them and the font.

Claude Code, Codex, Antigravity and Ollama belong to their companies, which did not make this app and do not support it. The app shows their names, and not their logos.
