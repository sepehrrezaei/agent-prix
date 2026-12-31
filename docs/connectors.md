# Add a service to Agent Prix

For a tool you control, publish a small JSON file for each job. This works with a running app without rebuilding it. For an agent with hooks or a usage API, [write a Swift connector](#write-a-swift-connector).

## Publish a job

Run this example with Python 3 while Agent Prix is open. Watch the same car work, wait for you, resume and finish. The example uses a fresh ID and leaves the final snapshot for the app to park.

```python
import json
import time
import uuid
from pathlib import Path

folder = Path.home() / "Library/Application Support/agent-prix/jobs"
folder.mkdir(mode=0o700, parents=True, exist_ok=True)
job = folder / f"demo.{uuid.uuid4().hex[:8]}.json"
scratch = job.with_suffix(".tmp")

try:
    for state in ("working", "needsYou", "working", "finished"):
        with scratch.open("x", encoding="utf-8") as out:
            json.dump({"version": 1, "state": state}, out)
        scratch.replace(job)
        time.sleep(5)
finally:
    scratch.unlink(missing_ok=True)

```

### Job files v1

Use `~/Library/Application Support/agent-prix/jobs/<tool>.<job>.json`. Each part before the extension must be 1–32 lowercase ASCII letters, digits, hyphens or underscores. For example, `runner.build-7.json` identifies the service `job-runner` and session `build-7`. Two tools may use the same job ID. Use a fresh ID for a new run.

```json
{"version":1,"state":"needsYou"}
```

| State | Meaning |
| --- | --- |
| `working` | Work is in progress, including after a question was answered. |
| `needsYou` | The tool is waiting for the user. |
| `finished` | Work completed successfully. |
| `interrupted` | Work was cancelled or failed. |

- Write a UTF-8 object of at most 4,096 bytes. Both fields are required. Unknown fields are ignored. Use non-sensitive IDs because they can appear on screen and in the local work log. Keep prompts, paths, credentials and answers out of the files.
- Publish with an atomic rename in the same folder. Agent Prix checks about every two seconds and sees only the latest state. Leave a final state in place for several polls. The app never writes to the jobs folder.
- Refresh the modification time every 20 seconds while active. Deleting a current file removes its car immediately. For working and waiting jobs, a file older than 60 seconds gets another 25 seconds from the first stale observation to refresh after sleep. If it stays stale, its car leaves.
- A tool may publish `finished` or `interrupted` and exit. Leave that file in place so the app can see it. Once seen, the normal “Keep parked cars for” setting applies even after the snapshot ages out. Clean up your own old files on a later run.
- Keep this directory private to your user. Use regular files owned by that account. Symlinks, pipes, future timestamps, invalid JSON and unsupported versions or states are ignored. An invalid replacement withdraws the previous job until a valid snapshot arrives.
- The reader examines at most 4,096 directory entries, reads up to 256 fresh candidates and accepts at most 64 jobs per poll. Old files only count toward the directory limit. Check the macOS console for a job folder limit warning. Which entries are seen beyond these limits is unspecified.

The [agent-activity protocol](https://github.com/shakkspear/agent-activity/blob/94dd5ee3b2512eb12013c64ba1050ebbe49333bf/PROTOCOL.md) inspired local publishing. Agent Prix uses its own per-job format with an explicit waiting state. It does not import an index or action streams.

## Write a Swift connector

Start with the [compiled sample and its tests](../Tests/RaceConnectorsTests/SampleConnectorTests.swift). The [protocols](../Sources/RaceCore/Connector.swift) live in RaceCore. Implement them in a new folder under `Sources/RaceConnectors`. A new service ID needs no change to the core.

Here is a minimal hook that accepts a JSON string containing a session ID and reports work starting.

```swift
import Foundation
import RaceCore

struct Runner: PushConnector {
    let service = ServiceID(rawValue: "runner")

    func updates(from input: HookInput) -> [ConnectorUpdate] {
        guard let id = try? JSONDecoder().decode(String.self, from: input.payload),
              !id.isEmpty, id.utf8.count <= 64 else { return [] }
        return [.agent(AgentEvent(
            agent: AgentID(service: service, session: id),
            kind: .working, time: input.receivedAt, process: input.process
        ))]
    }
}
```

1. Give the service a unique stable ID. Reserve the `job-` prefix for files. Keep the same session ID across events. Map questions to `.needsYou`, resumed work to `.working`, completion to `.finished`, cancellation to `.interrupted` and a closed session to `.left`.
2. Register `Runner()` in [RaceConnectors.push](../Sources/RaceConnectors/RaceConnectors.swift). Configure the agent to invoke `"$HOME/.agent-prix/bin/agent-prix-helper" --service runner` with its JSON on stdin. The app creates this link when you connect an agent. If the launcher does not expand shell variables, supply the absolute path to the helper. Registration alone does not install a hook. The helper must return quickly. Avoid file and network access, drop conversation text and return an empty array for unknown input. Override `answer(to:)` only for a neutral response required by the agent.
3. For usage limits, implement `PollConnector` and add it to `RaceConnectors.poll`. Choose a reasonable interval, respect cancellation and report an unknown tank or no updates on failure. For a local source independent of shell discovery, see [JobFiles](../Sources/RaceConnectors/JobFiles.swift) and its registration in [RaceApp](../Sources/RaceApp/RaceApp.swift).
4. Write tests under `Tests/RaceConnectorsTests` with synthetic input. Check malformed events, identity, state changes and that sensitive fields never reach serialized updates. Run `swift test --filter SampleConnectorTests`, `swift test --filter JobFilesTests` and then `./scripts/check.sh`. See [recorded events](recorded-events.md) before sharing any fixtures.
