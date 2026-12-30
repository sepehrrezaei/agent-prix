#!/usr/bin/python3 -I
"""Tests for the two scripts beside this file. scripts/check.sh runs them."""
import glob
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
RECORDER, CLEANER = os.path.join(HERE, "record-event.py"), os.path.join(HERE, "clean-recordings.py")
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("clean_recordings", CLEANER)
cleaning = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cleaning)

SECRET = "Private Client"


def clean(payload, **raw):
    event = {"service": "claude-code", "event": "Stop", "time": 1, "payload": payload, "environment": {},
             "processes": []}
    return cleaning.Cleaner().event({**event, **raw})


class CleanerTests(unittest.TestCase):
    def test_private_text_is_gone_wherever_it_is(self):
        fields = list(cleaning.FIELDS) + ["name", "status", "destination", "type", "new_field"]
        payload = {}
        for field in fields:
            for value in (SECRET, [SECRET], {SECRET: SECRET}, [{SECRET: SECRET, "name": SECRET, "id": SECRET}]):
                payload[field] = value
                self.assertNotIn(SECRET, json.dumps(clean(payload)), field)
        for field in ("tool_input", "tool_response", "permission_suggestions"):
            self.assertNotIn(field, clean({field: {"name": SECRET, "reason": SECRET, SECRET: 1}})["payload"])
        inside = {"toolCall": {"id": SECRET, "name": SECRET, "args": {"name": SECRET}},
                  "background_tasks": [{"id": SECRET, "status": SECRET, "type": SECRET, SECRET: SECRET}]}
        self.assertNotIn(SECRET, json.dumps(clean(inside)))
        self.assertNotIn(SECRET, json.dumps(clean(
            SECRET, environment={"TERM_PROGRAM": SECRET, SECRET: SECRET},
            processes=[{"pid": 1, "name": "/x/" + SECRET}])))

    def test_private_model_names_are_removed(self):
        for key in ("model", "modelName"):
            for name in ("claude-private", "gemini-helium-high-client", "gpt-6.3-astra.internal"):
                self.assertEqual(clean({key: name})["payload"][key], "removed")

    def test_redaction_notice_counts_names_without_printing_them(self):
        with tempfile.TemporaryDirectory() as root:
            os.mkdir(os.path.join(root, "raw"))
            secret = "gemini-private-client"
            event = clean({})
            event.update(time=1, payload={"model": secret, "modelName": secret})
            with open(os.path.join(root, "raw", "event.json"), "w") as file:
                json.dump(event, file)
            result = subprocess.run([sys.executable, "-I", CLEANER, root, os.path.join(root, "out")],
                                    check=True, text=True, capture_output=True)
            self.assertIn("1 model name was removed", result.stderr)
            self.assertNotIn(secret, result.stderr + result.stdout)

    def test_what_the_tests_need_stays(self):
        payload = {
            "session_id": "abc", "hook_event_name": "Notification", "notification_type": "permission_prompt",
            "message": SECRET, "tool_name": "Bash", "model": "claude-haiku-5-5", "cwd": "/Users/x/" + SECRET,
            "background_tasks": [{"id": "abc", "type": "subagent", "status": "running", "description": SECRET}],
        }
        self.assertEqual(clean(payload, environment={"CLAUDE_CODE_ENTRYPOINT": "sdk-cli"}), {
            "service": "claude-code", "event": "Stop", "seconds": 0, "processes": [],
            "environment": {"CLAUDE_CODE_ENTRYPOINT": "sdk-cli"},
            "payload": {
                "session_id": "id-1", "hook_event_name": "Notification", "notification_type": "permission_prompt",
                "message": "removed", "tool_name": "Bash", "model": "claude-haiku-5-5", "cwd": "/sample/project",
                "background_tasks": [
                    {"id": "id-1", "type": "subagent", "status": "running", "description": "removed"}],
            },
        })
        self.assertEqual(clean({"notification_type": "idle_prompt"})["payload"], {"notification_type": "idle_prompt"})
        self.assertEqual(clean({"tool_name": "mcp__client__search"})["payload"], {"tool_name": "removed"})

    def test_the_recordings_are_clean(self):
        files = glob.glob(os.path.join(HERE, "../../Tests/RaceConnectorsTests/Recordings/*.jsonl"))
        self.assertGreater(len(files), 20)
        for path in files:
            cleaner = cleaning.Cleaner()
            with open(path) as f:
                for line in f:
                    event = json.loads(line)
                    again = cleaner.event({**event, "time": 1, "processes": [{"name": p} for p in event["processes"]]})
                    self.assertEqual(again["payload"], event["payload"], path)
                    self.assertEqual(again["environment"], event["environment"], path)
                    self.assertEqual(again["processes"], event["processes"], path)


class RecorderTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = folder.name

    def record(self, code="", raw="raw"):
        """Runs the recorder like a hook does, after `code` has changed something."""
        start = (f"import runpy, subprocess, sys\n{code}\n"
                 f"sys.argv = ['x', 'codex', 'Stop', {os.path.join(self.folder, raw, 'codex')!r}]\n"
                 f"runpy.run_path({RECORDER!r}, run_name='__main__')")
        result = subprocess.run(
            [sys.executable, "-I", "-c", start], input=json.dumps({"prompt": SECRET}), capture_output=True, text=True,
            env={"TMPDIR": self.folder})
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, "{}\n", ""))

    def read(self, path):
        with open(os.path.join(self.folder, path)) as f:
            return f.read()

    def events(self):
        return [json.loads(self.read(path)) for path in glob.glob(os.path.join(self.folder, "raw/codex/*.json"))]

    def test_saves_the_event(self):
        self.record()
        self.assertEqual([e["payload"] for e in self.events()], [{"prompt": SECRET}])
        self.assertTrue(self.events()[0]["processes"])
        self.assertFalse(os.path.exists(os.path.join(self.folder, "raw/failures.log")))

    def test_saves_the_event_without_its_processes(self):
        self.record("def fail(*a, **k): raise subprocess.TimeoutExpired('ps', 1)\nsubprocess.run = fail")
        self.assertEqual([e["processes"] for e in self.events()], [[]])
        self.assertIn("codex Stop processes TimeoutExpired", self.read("raw/failures.log"))

    def test_says_that_an_event_is_lost(self):
        # A file where the folder should be.
        with open(os.path.join(self.folder, "raw"), "w"):
            pass
        self.record()
        log = self.read("failures.log")
        self.assertIn("codex Stop event", log)
        self.assertNotIn(SECRET, log)
        self.assertEqual(os.stat(os.path.join(self.folder, "failures.log")).st_mode & 0o777, 0o600)


if __name__ == "__main__":
    unittest.main()
