import Darwin
import Foundation
import RaceConnectors
import RaceCore
import Testing

@Suite final class JobFilesTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    private let files = FileManager.default
    private var file: URL { folder.appending(path: "runner.build.json") }

    init() throws {
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
    }

    deinit { try? files.removeItem(at: folder) }

    private func write(_ state: String) throws {
        try Data(#"{"version":1,"state":"\#(state)","prompt":"secret"}"#.utf8).write(to: file, options: .atomic)
    }

    @Test func followsOneCarThroughItsJob() async throws {
        let reader = JobFiles(folder: folder)
        var race = RaceStore()
        for state in [AgentState.working, .needsYou, .working, .finished] {
            try write(state.rawValue)
            let updates = await reader.poll(now: Date())
            #expect(updates.count == 1)
            #expect(!String(decoding: try JSONEncoder().encode(updates), as: UTF8.self).contains("secret"))
            for update in updates { race.apply(update) }
            let car = try #require(race.snapshot.agents.first)
            #expect(car.state == state && car.service.rawValue == "job-runner" && car.sessionName == "build")
        }
        #expect(await reader.poll(now: Date()).isEmpty)
        try files.removeItem(at: file)
        for update in await reader.poll(now: Date()) { race.apply(update) }
        #expect(race.snapshot.agents.isEmpty)
    }

    @Test func ignoresBrokenNeighboursAndExpiresStaleJobs() async throws {
        let reader = JobFiles(folder: folder)
        try write("working")
        let invalid = ["{", "[]", #"{"version":2,"state":"working"}"#,
                       #"{"version":1,"state":"unknown"}"#, String(repeating: "[", count: 3000),
                       String(repeating: " ", count: 4097) + #"{"version":1,"state":"working"}"#]
        for (i, text) in invalid.enumerated() {
            try Data(text.utf8).write(to: folder.appending(path: "bad.job\(i).json"))
        }
        try files.createSymbolicLink(at: folder.appending(path: "bad.link.json"), withDestinationURL: file)
        try files.copyItem(at: file, to: folder.appending(path: "bad name.job.json"))
        #expect(mkfifo(folder.appending(path: "bad.pipe.json").path(percentEncoded: false), 0o600) == 0)
        let now = Date()
        let id = AgentID(service: ServiceID(rawValue: "job-runner"), session: "build")
        #expect(await reader.poll(now: now) == [.agent(AgentEvent(agent: id, kind: .working, time: now, sessionName: "build"))])
        #expect(await reader.poll(now: now).isEmpty)
        let heartbeat = now.addingTimeInterval(30)
        try files.setAttributes([.modificationDate: heartbeat], ofItemAtPath: file.path(percentEncoded: false))
        #expect(await reader.poll(now: heartbeat).count == 1)
        let wake = heartbeat.addingTimeInterval(61)
        #expect(await reader.poll(now: wake).isEmpty)
        let later = wake.addingTimeInterval(25)
        #expect(await reader.poll(now: later) == [.agent(AgentEvent(agent: id, kind: .left, time: later))])
        #expect(await reader.poll(now: later).isEmpty)
    }

    @Test(arguments: ["finished", "interrupted"])
    func terminalJobsFollowTheParkingPreference(state: String) async throws {
        let reader = JobFiles(folder: folder)
        var race = RaceStore()
        race.leaveAfter = 300
        try write(state)
        let now = Date()
        for update in await reader.poll(now: now) { race.apply(update) }
        for seconds in [61.0, 120, 420] {
            let time = now.addingTimeInterval(seconds)
            #expect(await reader.poll(now: time).isEmpty)
            race.advance(to: time, isRunning: { _ in true })
            if seconds < 300 {
                #expect(race.snapshot.agents.first?.state == .parked)
            } else {
                #expect(race.snapshot.agents.isEmpty)
            }
        }
    }

    @Test func wakingUpAllowsAHeartbeatBeforeRemovingTheCar() async throws {
        let reader = JobFiles(folder: folder)
        try write("needsYou")
        let now = Date()
        #expect(await reader.poll(now: now).count == 1)
        let wake = now.addingTimeInterval(3600)
        #expect(await reader.poll(now: wake).isEmpty)
        let refresh = wake.addingTimeInterval(20)
        try files.setAttributes([.modificationDate: refresh], ofItemAtPath: file.path(percentEncoded: false))
        #expect(await reader.poll(now: refresh).count == 1)
        #expect(await reader.poll(now: refresh.addingTimeInterval(61)).isEmpty)
        try files.removeItem(at: file)
        #expect(await reader.poll(now: refresh.addingTimeInterval(62)).count == 1)
    }

    @Test func oldFilesDoNotHideNewJobs() async throws {
        let now = Date()
        for index in 0..<300 {
            let old = folder.appending(path: "old.job\(index).json")
            try Data("{}".utf8).write(to: old)
            try files.setAttributes([.modificationDate: now.addingTimeInterval(-120)], ofItemAtPath: old.path())
        }
        try write("working")
        #expect(await JobFiles(folder: folder).poll(now: Date()).count == 1)
    }

    @Test func separatesToolsAndLimitsTheNumberOfCars() async throws {
        let reader = JobFiles(folder: folder)
        try write("interrupted")
        try files.copyItem(at: file, to: folder.appending(path: "codex.build.json"))
        #expect(await reader.poll(now: Date()).count == 2)
        for index in 0..<70 {
            try files.copyItem(at: file, to: folder.appending(path: "tool.job\(index).json"))
        }
        #expect(await JobFiles(folder: folder).poll(now: Date()).count == 64)
    }
}
