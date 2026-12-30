# What the services really send

Recorded on 26 December 2026 on one Mac: Claude Code 2.1.352, Codex 0.180.0 and Antigravity CLI 1.5.30, all in the terminal. The cleaned recordings are in [Tests/RaceConnectorsTests/Recordings](../Tests/RaceConnectorsTests/Recordings).

"Without a person" means a run such as `claude -p`, `codex exec` or `agy -p`, where no question can be shown.

Antigravity was tried again on 28 December 2026 with version 1.6.4, with the app connected to it. Three recordings are from that day: `antigravity-asks`, `antigravity-background` and `antigravity-helper-last`.

## Which event means what

| Moment | Claude Code | Codex | Antigravity |
| --- | --- | --- | --- |
| Starts | `SessionStart` | `SessionStart` | `SessionStart` |
| Working | `UserPromptSubmit`, `PreToolUse`, `PostToolUse` | the same | `PreInvocation`, `PreToolUse`, `PostToolUse`, `PostInvocation` |
| Asks a question | `PermissionRequest` (question on screen not recorded yet) | `PermissionRequest` | **no event** when it asks for permission: `PreToolUse` comes just before. When the agent asks something itself, `PreToolUse` for `ask_question`, and `PostToolUse` after the answer |
| Answered yes | not recorded yet | no event at the answer. `PostToolUse` after the command ran | the same |
| Answered no | not recorded yet | `Interrupt` (answered with Escape) | **no event** |
| Finished | `Stop` | `Stop` | `Stop`, with `fullyIdle` |
| Cancelled | **no event** but `SessionEnd` (without a person) | `Interrupt` | **no event** |
| Closed | `SessionEnd` | `SessionEnd` | **no event** |
| Killed | no event | no event | no event |

## Answers

**Does a permission request ever fire when nobody is asked?** Yes, in Claude Code and in Codex. Without a person, both send `PermissionRequest`, refuse by themselves and carry on. The next event came within 2.2 seconds. So the event alone must not show "Needs you" at once.

**Which events arrive from desktop apps and editors?** Not recorded yet. See the gaps.

**Can we tell which Antigravity model group an agent uses?** The model, yes: every event has `modelName`, such as `gemini-helium-high`. Only one model was recorded, and the event does not name the group, so the connector must match the model name to a group. A name that matches none is "Unknown".

**Can we tell when Claude Code runs on a local model?** Yes, for Ollama and LM Studio at their usual addresses. Every hook gets `ANTHROPIC_BASE_URL`, both when it was set in the shell and when it is in a settings file. This was tried with a small stand-in for a model server, as this Mac has none. The app looks for the addresses from the guides of [Ollama](https://docs.ollama.com/integrations/claude-code) (port 11434 on this Mac, or `ollama.com`) and [LM Studio](https://lmstudio.ai/docs/integrations/claude-code) (port 1234).

Any other address keeps the Claude tank, because it may be a company's gateway or a proxy that leads to Claude. So a local model on another port counts as Claude. The model's name does not help: only some events have it, and it can be anything.

## Sub-agents

- **Claude Code:** `SubagentStart` and `SubagentStop` with `agent_id`. A sub-agent's own tool events have the parent's `session_id` plus that `agent_id`. The parent can send `Stop` while a sub-agent still runs. When it ends, the parent gets a `UserPromptSubmit` that no person typed.
- **Codex:** the same two events and `agent_id`. The parent waited, and sent `Stop` after the sub-agent ended.
- **Antigravity:** a sub-agent is a conversation of its own, with its own `SessionStart` and `Stop`. Its `rootConversationId` is the parent's `conversationId`. In every other conversation the two are equal. The parent can send its last `Stop` with `fullyIdle: false` while the helper still runs, and nothing after the helper has ended (`antigravity-helper-last`). In other runs it sent one more `Stop`.

## What this means for the connectors

- Antigravity cannot report that it waits for permission, or "cancelled". After `PreToolUse`, a long command and an open permission question look the same. The app must not show one as the other. Only `ask_question` is certain. Antigravity sends nothing when the user cancels, so a car with such an open question stays on "Needs you" until the next prompt or until the agent closes.
- When the parent sends `Stop` with `fullyIdle: false` while a helper is running, the car finishes 5 seconds after the last helper stops, unless the parent speaks again. If the last helper stopped up to 5 seconds before the parent with no new parent invocation or tool activity, the same wait starts at the parent’s stop. The parent’s closing `PostInvocation` does not start new work. This reverse order is covered by a synthetic test only. If a command also runs in the background then, the flag comes too early, and the car drives on when the command ends.
- Codex runs a project's hooks only after the project is trusted, and any hook only after the user has reviewed it. The setup must tell the user. Codex 0.180.0 in the terminal asks by itself at its start, seen on 28 December 2026: "Hooks need review", with "1. Review hooks", "2. Trust all and continue" and "3. Continue without trusting (hooks won't run)". What the ChatGPT app does is not recorded.
- Codex waits for each hook, so the app uses none for its `PreToolUse`: every recording gives the same race without it. The 10 minutes until "No signal" then count from the last news before a command, not from its start. And when `codex exec` refuses a permission by itself and goes on, the car can say "Your turn" for the whole next command, although nobody is asked. No recording has this case. Copies of the app from before 29 December 2026 added that hook too. It does no harm, and goes when the connection is removed.
- Claude Code's `cwd` follows the agent into other folders. The project is in `CLAUDE_PROJECT_DIR`, in the hook's environment. When the user moves the session to another folder with `/cd`, the car should keep the name of the old project, going by [the documentation](https://code.claude.com/docs/en/hooks). This is not recorded.
- Several agents in one folder can be told apart by their session or conversation id, which was different in every recording.
- The hook's parent process was the agent itself (`claude`, `codex`, `agy`) in every recording.
- Codex 0.180.0 in a terminal can run its agents in one background process for all windows. This was seen on 28 December 2026, with the app connected. The hooks then get the environment of the window that started that process first, so the app names none for such an agent: the details show no "App" line and no "Open" button. The process does not end with a window: an agent whose window is killed really works on. After a window was closed, its car left within about a minute.

## Gaps

- Claude Code with a person at the keyboard: question, yes, no and Escape.
- The Claude, ChatGPT (Codex) and Antigravity desktop apps.
- Two agents at the same time in one folder, for Claude Code and Codex. With Antigravity it works.
- Editors: Visual Studio Code is installed, but without an extension for any of the three services.
- Claude Code on a real local model, and what `ollama launch claude` sets.
- Usage answers. Codex and Antigravity limits are read by their own connectors, and Claude Code's by its status line. That data comes only with a person at the keyboard, so the code follows [the documentation](https://code.claude.com/docs/en/statusline) and no real recording yet.

## Record again

The hooks live in a throwaway sample project, so no settings file of the user needs a hook. Codex and Antigravity do save that the folder is trusted, in `~/.codex/config.toml` and `~/.gemini/antigravity-cli/settings.json`. Remove that entry afterwards, and compare before restoring a backup: the apps write to these files too.

```bash
python3 -I scripts/recording/make-sample.py recordings-local/sample recordings-local/raw
```

Run an agent in `recordings-local/sample`. Set `RECORDING_SCENARIO` first to give the recording a name. Then:

```bash
python3 -I scripts/recording/clean-recordings.py recordings-local/raw recordings-local/clean
```

The cleaner keeps only the fields it knows. It prints the names of others, and says when the recorder noted a problem in `failures.log`. Then an event that is missing may have come after all. Read the cleaned files yourself before you add them.
