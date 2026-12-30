#!/usr/bin/python3 -I
"""Turn raw recordings into test data without private text.

    clean-recordings.py <raw folder> <output folder> [old=new ...]

Each scenario becomes one file with one event per line. Only the fields listed
here are kept, each at its own place, and a name only if it is a known one. Ids
become short made-up ones, folders become /sample/..., and other text becomes
"removed". Everything else is left out, with its key: what tools get and answer
can hold anything. The names of unknown fields at the top are printed, so that a
person can decide about them.
"old=new" renames a scenario; "old=" leaves it out.
"""
import collections
import glob
import json
import os
import sys

EVENTS = {
    "SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PermissionDenied", "PostToolUse",
    "PostToolUseFailure", "Notification", "SubagentStart", "SubagentStop", "Stop", "StopFailure", "Interrupt",
    "Elicitation", "ElicitationResult", "SessionEnd", "PreInvocation", "PostInvocation",
}
TOOLS = {
    "Agent", "Bash", "Edit", "Glob", "Grep", "Read", "Task", "WebFetch", "WebSearch", "Write", "apply_patch",
    "collaborationspawn_agent", "collaborationwait_agent", "invoke_subagent", "read_file", "run_command",
    "ask_question", "send_message", "write_file",
}
AGENTS = {"default", "Explore", "general-purpose", "Plan", "research"}
# A person can give a local model any name.
# Keep only the exact names reviewed in the checked-in fixtures.
MODEL = {"claude-haiku-5-5", "gemini-helium-high", "gemini-helium-low", "gpt-6.3-astra"}

ID, LOG, FOLDER, TEXT, PLAIN = "id", "log", "folder", "text", "plain"

# What to do with each field. A set holds the values that are kept,
# and PLAIN means numbers, true and false. A dictionary describes the fields
# inside, and a list with one entry describes every entry.
FIELDS = {
    "hook_event_name": EVENTS, "hookEventName": EVENTS,
    "notification_type": {
        "permission_prompt", "idle_prompt", "auth_success", "elicitation_dialog", "elicitation_url_dialog",
        "elicitation_complete", "elicitation_response", "agent_needs_input", "agent_completed",
    },
    "source": {"startup", "resume", "clear", "compact"},
    "reason": {"clear", "resume", "logout", "prompt_input_exit", "bypass_permissions_disabled", "other"},
    "terminationReason": {"NO_TOOL_CALL", "USER_CANCELED", "ERROR"},
    "permission_mode": {"default", "plan", "acceptEdits", "auto", "dontAsk", "bypassPermissions"},
    "model": MODEL, "modelName": MODEL,
    "tool_name": TOOLS, "agent_type": AGENTS,
    "session_id": ID, "prompt_id": ID, "turn_id": ID, "tool_use_id": ID, "agent_id": ID,
    "conversationId": ID, "rootConversationId": ID,
    "transcript_path": LOG, "agent_transcript_path": LOG, "transcriptPath": LOG, "artifactDirectoryPath": LOG,
    "cwd": FOLDER, "workspacePaths": [FOLDER],
    "prompt": TEXT, "message": TEXT, "title": TEXT, "session_title": TEXT, "last_assistant_message": TEXT,
    "lastUserInput": TEXT, "result": TEXT, "error": TEXT,
    "stop_hook_active": PLAIN, "duration_ms": PLAIN, "fullyIdle": PLAIN, "continuationActive": PLAIN,
    "executionNum": PLAIN, "initialNumSteps": PLAIN, "invocationNum": PLAIN, "stepIdx": PLAIN,
    "effort": {"level": {"low", "medium", "high", "xhigh", "max"}},
    "context_window": {"context_window_size": PLAIN},
    "background_tasks": [{
        "id": ID, "type": {"subagent", "shell"}, "status": {"running", "completed", "failed"},
        "agent_type": AGENTS, "description": TEXT,
    }],
    "toolCall": {"id": ID, "name": TOOLS},
}
ENVIRONMENT = {
    "TERM_PROGRAM": {"Apple_Terminal", "iTerm.app", "vscode", "ghostty", "WarpTerminal", "WezTerm"},
    "__CFBundleIdentifier": {
        "com.apple.Terminal", "com.googlecode.iterm2", "com.microsoft.VSCode", "com.anthropic.claudefordesktop",
        "com.openai.codex", "com.openai.chat", "com.google.antigravity",
    },
    "CLAUDECODE": {"1"},
    "CLAUDE_CODE_ENTRYPOINT": {"cli", "sdk-cli", "claude-desktop", "claude-vscode"},
}
PROCESSES = {"claude", "codex", "agy", "node", "sh", "bash", "zsh"}
LEFT_OUT = object()


class Cleaner:
    def __init__(self):
        self.removed_models = set()
        self.ids, self.start, self.unknown = {}, None, set()

    def value(self, rule, value, key):
        if isinstance(rule, dict):
            return self.fields(rule, value) if isinstance(value, dict) else LEFT_OUT
        if isinstance(rule, list):
            if not isinstance(value, list):
                return LEFT_OUT
            values = [self.value(rule[0], v, key) for v in value]
            return [v for v in values if v is not LEFT_OUT]
        if rule == PLAIN:
            return value if isinstance(value, (bool, int, float)) else LEFT_OUT
        if value is None or value == "":
            return value
        if not isinstance(value, str):
            return LEFT_OUT
        if rule == ID:
            return self.ids.setdefault(value, f"id-{len(self.ids) + 1}")
        if rule == LOG:
            return "/sample/logs/" + key
        if rule == FOLDER:
            return "/sample/project"
        if isinstance(rule, set) and value in rule:
            return value
        if rule is MODEL and value != "removed":
            self.removed_models.add(value)
        return "removed"

    def fields(self, rules, values):
        cleaned = {key: self.value(rules[key], v, key) for key, v in values.items() if key in rules}
        return {key: v for key, v in cleaned.items() if v is not LEFT_OUT}

    def event(self, raw):
        self.start = self.start or raw["time"]
        payload = raw["payload"] if isinstance(raw["payload"], dict) else {}
        self.unknown |= payload.keys() - FIELDS.keys()
        names = [os.path.basename(p["name"]) for p in raw["processes"][:1]]
        return {
            "service": raw["service"], "event": raw["event"], "seconds": round(raw["time"] - self.start, 2),
            "payload": self.fields(FIELDS, payload),
            "environment": self.fields(ENVIRONMENT, raw["environment"]),
            "processes": [name if name in PROCESSES else "removed" for name in names],
        }


def main(raw, out, *renames):
    renames = dict(r.split("=", 1) for r in renames)
    scenarios = collections.defaultdict(list)
    for path in glob.glob(os.path.join(raw, "*", "*.json")):
        with open(path) as f:
            event = json.load(f)
        label = event.get("scenario") or event["service"] + "-basic"
        label = renames.get(label, label)
        if label:
            scenarios[label].append(event)
    unknown, removed_models = set(), set()
    for label, events in sorted(scenarios.items()):
        cleaner = Cleaner()
        os.makedirs(out, exist_ok=True)
        with open(os.path.join(out, label + ".jsonl"), "w") as f:
            for event in sorted(events, key=lambda e: e["time"]):
                f.write(json.dumps(cleaner.event(event), sort_keys=True) + "\n")
        unknown |= cleaner.unknown
        removed_models |= cleaner.removed_models
    if removed_models:
        count = len(removed_models)
        what = "model name was" if count == 1 else "model names were"
        print(f"{count} {what} removed. Add only verified public names to MODEL.", file=sys.stderr)
    if unknown:
        print("Left out, because this script does not know them:", ", ".join(sorted(unknown)), file=sys.stderr)
    failures = os.path.join(raw, "failures.log")
    if os.path.exists(failures):
        with open(failures) as f:
            print(f"{len(f.readlines())} problems while recording, so some events may be missing: {failures}",
                  file=sys.stderr)


if __name__ == "__main__":
    main(*sys.argv[1:])
