import Foundation
import RaceConnectors
import RaceCore

// Prints every agent and every limit, for people who work on the app.

let usage = """
    Prints every agent and every limit that the running app knows.
    Without the app it can still ask for the limits, but it knows no agents.

      --demo NAME   Print a made-up race once instead. The names are
                    \(DemoSituation.allCases.map(\.rawValue).joined(separator: ", ")).
      --watch       Keep printing whenever something changes. Stop with Control-C.
    """

var watches = false
switch StatusArguments(Array(CommandLine.arguments.dropFirst())) {
case .report(let watch):
    watches = watch
case .demo(let situation):
    let race = DemoRace(situation).engine.snapshot
    print(StatusSource.text(for: race, settings: StatusSource.savedSettings(), at: Date()))
    exit(0)
case .help:
    print(usage)
    exit(0)
case .notUnderstood:
    print(usage)
    exit(2)
}

/// Asks every service at the same time.
@Sendable func askForLimits() async -> [Tank] {
    await withTaskGroup(of: [ConnectorUpdate].self) { group in
        for connector in RaceConnectors.poll { group.addTask { await connector.poll(now: Date()) } }
        var store = RaceStore()
        for await updates in group { updates.forEach { store.apply($0) } }
        return store.snapshot.tanks.sorted { $0.account.service.rawValue < $1.account.service.rawValue }
    }
}

let source = StatusSource(askForLimits: askForLimits)

// Show each report at once, also when the output goes to a file.
setvbuf(stdout, nil, _IOLBF, 0)
var last = await source.report()
print(last)
while watches {
    try? await Task.sleep(for: .seconds(1))
    let next = await source.report()
    guard next != last else { continue }
    last = next
    // On a screen the new report replaces the old one.
    print(isatty(STDOUT_FILENO) == 1 ? "\u{1B}[2J\u{1B}[H" : "\n---\n", terminator: "")
    print(next)
}
