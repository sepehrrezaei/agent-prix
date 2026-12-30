# End-to-end tests

These tests start the real app and use it like a person does: they click its icon, press its buttons, type passwords and choose files in the windows of the Mac. The other tests check the parts, mostly without a window.

```bash
./scripts/e2e.sh            # everything
./scripts/e2e.sh Backup     # only the tests with "Backup" in their name
E2E_LANGUAGE=nl ./scripts/e2e.sh
E2E_TWO_DISPLAYS=1 ./scripts/e2e.sh Panel
```

## What you need

- A Mac with a screen, and Xcode, as for the other tests.
- Permission to use other apps: System Settings, Privacy & Security, **Accessibility**. Allow the app that you start the script from: Terminal, iTerm, or your editor if you use the terminal in there. Do not allow Agent Prix, which does not need it. Quit that app and open it again after that. You can take the permission away again afterwards.
- No hands on the pointer and the keyboard until it ends. The tests type only while the app is in front.

You need no account, no agent and no internet.

## Your own settings are safe

- The script builds a copy of the app with another name, "Agent Prix Test". It has its own folders, so it can run beside your own app.
- Each test makes a home folder in `/Users/Shared` with made-up settings and made-up `claude`, `codex` and `agy` commands, and deletes it afterwards.
- The Mac itself also refuses the test copy, and the hooks and commands that the tests start, every write in your real home folder (`sandbox-exec`). They cannot even read your real `~/.claude`, `~/.codex`, `~/.gemini` and the folders of your own Agent Prix. The script checks first that the Mac really refuses to write.
- After a run that was stopped, the next one closes the backups that it left open. It touches only those inside its own folders in `/Users/Shared`.
- Only `~/.agent-prix-test` is in your real home folder, because the app and its helper always meet there. The script deletes it.

## On GitHub

`.github/workflows/end-to-end.yml` runs the same script on a Mac of GitHub. It never starts by itself. Once it is on the main branch, start it on the Actions page: choose “End-to-end tests”, then “Run workflow”. To run it for each pull request too, add the line that is named at the top of the file.

It has not run there yet. GitHub's Macs should have the permission already, but nobody has tried it with these tests.

## What is covered

| Part | Scenarios |
| --- | --- |
| First start | Connect all three agents and see their cars. Nothing connected. No agent on this Mac. Connect only one. Codex waits for approval. See the changes first. Add the lines by hand, with a mistake |
| Panel | Its place under the icon, before and after a click on a car. Close it with the icon and with Escape. The demo ends with the panel. Close it over another window of the app. More than six cars. The menu of a right click. A second copy of the app |
| Race | Recorded events of real agents go through the hooks that the app wrote: working, your turn, finished, closed and killed. Two agents in one folder. Limits of all three. No text of a conversation is kept |
| Settings | Switches of agents that are connected and not. “Connect…” is only about the agent beside it. Remove connections, and get the same files back. The look after a restart. Hide the icon. Local models |
| Backup | Save with a password, also under a name without `.dmg`. Different passwords. Cancel. Replace an older file. Restore a damaged file, with a wrong password first, with a new backup, and cancelled. Bring back a deleted file. The restore page is whole and stays awake. A restore that ends a connection says so, and “Connect again…” brings it back. A backup with nothing in it replaces no other one. The backup in use is never replaced |

## What is not covered

- **Real agents.** Their events are recordings, and their limits are made up. A new version of an agent can behave in another way, see [recorded-events.md](recorded-events.md).
- **Notifications and "Open at login".** The Mac asks a person about both.
- **How it looks.** A person has to compare the pictures that the other checks draw.
- A click in another app, which also closes the panel, and times that take minutes, such as a car that parks. The other tests cover the times.

## When a test fails

It says what it waited for. What was on screen then is in `.build/e2e/failures`, as text. On GitHub, it is attached to the run. Look into the file before you share it: it can hold names from the window for files, such as the folders in its sidebar.

The test app defaults to English. The Dutch run sets its preferred language and locale without changing the Mac. The file replacement check accepts “Replace” and “Vervang” and reports which label appeared in the Dutch run. Unsupported language codes stop the script before cleanup. This does not substitute for a run on a Mac set to Dutch.

For the two-display run, use extended displays. The panel test clicks the actual icon and checks the panel against the display containing that icon. It fails if no second display is detected. Repeat with the menu bar on the other display. Neither hardware coverage nor a non-English system run is confirmed yet.

## Add a test

Take one from `Tests/EndToEndTests` as a start. `FakeHome` is the made-up home folder, `FakeAgent` plays recorded events, and `TestApp` finds things by the words that VoiceOver reads. So a button that a test cannot find may also be one that a blind person cannot find.
