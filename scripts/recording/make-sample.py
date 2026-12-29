#!/usr/bin/python3 -I
"""Make a sample project whose own hooks call record-event.py.

    make-sample.py <new folder> <folder for the raw recordings>

The hooks are in the sample project, so the user's own settings files are not
changed and other running sessions are not recorded.
"""
import json
import os
import shlex
import subprocess
import sys

RECORDER = os.path.join(os.path.dirname(os.path.abspath(__file__)), "record-event.py")
CLAUDE = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PermissionDenied",
          "PostToolUse", "PostToolUseFailure", "Notification", "SubagentStart", "SubagentStop",
          "Stop", "StopFailure", "Interrupt", "Elicitation", "ElicitationResult", "SessionEnd"]
CODEX = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse",
         "SubagentStart", "SubagentStop", "Stop", "Interrupt", "SessionEnd"]
ANTIGRAVITY = ["SessionStart", "PreToolUse", "PostToolUse", "PreInvocation", "PostInvocation", "Stop"]


def main(project, raw):
    project, raw = os.path.abspath(project), os.path.abspath(raw)
    os.makedirs(project)

    def handler(service, event):
        # SessionEnd and Interrupt allow at most 3 seconds in Codex.
        parts = ["/usr/bin/python3", "-I", RECORDER, service, event, os.path.join(raw, service)]
        return {"type": "command", "command": shlex.join(parts), "timeout": 3}

    def nested(service, events):
        return {"hooks": {e: [{"hooks": [handler(service, e)]}] for e in events}}

    antigravity = {e: [{"matcher": "*", "hooks": [handler("antigravity", e)]}] if "ToolUse" in e
                   else [handler("antigravity", e)] for e in ANTIGRAVITY}
    claude = nested("claude-code", CLAUDE)
    line = handler("claude-code", "StatusLine")
    claude["statusLine"] = {"type": "command", "command": line["command"]}
    for name, content in ((".claude/settings.json", claude),
                          (".codex/hooks.json", nested("codex", CODEX)),
                          (".agents/hooks.json", {"recording": antigravity})):
        path = os.path.join(project, name)
        os.makedirs(os.path.dirname(path))
        with open(path, "w") as f:
            json.dump(content, f, indent=2)
    with open(os.path.join(project, "notes.txt"), "w") as f:
        f.write("This is a sample project.\n")
    subprocess.run(["git", "init", "-q", project], check=True)


if __name__ == "__main__":
    main(*sys.argv[1:3])
