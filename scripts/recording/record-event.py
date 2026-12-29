#!/usr/bin/python3 -I
"""Save one hook event to a file. Used only to make test recordings.

    record-event.py <service> <event> <output folder>

It never changes what the agent does: it always exits 0 and prints only the
neutral answer that the service expects. What goes wrong is noted in
failures.log beside the output folder, or in the temporary folder of the user if
that is not possible, so that a lost event does not look like one that never came. The files it writes are raw. Run
clean-recordings.py before any of them goes into the repository.
"""
import json
import os
import subprocess
import sys
import tempfile
import time

# Values are kept only for these. For all others only the name is kept,
# because the environment can hold secrets.
SAFE_VALUES = {
    "TERM_PROGRAM", "__CFBundleIdentifier", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT",
}
NAMES_OF_INTEREST = ("CLAUDE", "CODEX", "ANTIGRAVITY", "GEMINI", "AGY", "VSCODE", "ANTHROPIC_BASE_URL")
CODEX_NEEDS_JSON = {"Stop", "SubagentStop", "Interrupt"}


def process_chain():
    """The names of the processes above this one, without their arguments."""
    chain, pid = [], os.getppid()
    while pid > 1 and len(chain) < 12:
        out = subprocess.run(["/bin/ps", "-o", "ppid=,comm=", "-p", str(pid)],
                             capture_output=True, text=True, timeout=1).stdout.strip()
        if not out:
            break
        parent, name = out.split(None, 1)
        chain.append({"pid": pid, "name": name})
        pid = int(parent)
    return chain


def note_failure(service, event, folder, step, error):
    """Holds no text of the event, only what failed."""
    line = f"{time.time():.3f} {service} {event} {step} {type(error).__name__}\n"
    for place in (os.path.dirname(os.path.abspath(folder)), tempfile.gettempdir()):
        try:
            os.makedirs(place, mode=0o700, exist_ok=True)
            path = os.path.join(place, "failures.log")
            with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_APPEND, 0o600), "a") as f:
                f.write(line)
            return
        except OSError:
            continue


def record(service, event, folder):
    raw = sys.stdin.read()
    now = time.time_ns()
    try:
        payload = json.loads(raw)
    except ValueError:
        payload = {"not_json": raw}
    # Nice to have, so the event counts more.
    try:
        processes = process_chain()
    except Exception as error:
        note_failure(service, event, folder, "processes", error)
        processes = []
    entry = {
        "scenario": os.environ.get("RECORDING_SCENARIO", ""),
        "service": service, "event": event, "time": now / 1e9, "payload": payload,
        "environment": {k: v for k, v in os.environ.items() if k in SAFE_VALUES},
        "environment_names": sorted(k for k in os.environ if k.startswith(NAMES_OF_INTEREST)),
        "processes": processes,
    }
    os.makedirs(folder, mode=0o700, exist_ok=True)
    path = os.path.join(folder, f"{now}-{os.getpid()}-{event}.json")
    with os.fdopen(os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as f:
        json.dump(entry, f, indent=2)


if __name__ == "__main__":
    service, event, folder = (sys.argv[1:] + ["", "", ""])[:3]
    try:
        record(service, event, folder)
    except Exception as error:
        try:
            note_failure(service, event, folder, "event", error)
        except Exception:
            pass
    if service == "antigravity":
        print('{"decision": "allow"}' if event == "Stop" else "{}")
    elif service == "codex" and event in CODEX_NEEDS_JSON:
        print("{}")
    sys.exit(0)
