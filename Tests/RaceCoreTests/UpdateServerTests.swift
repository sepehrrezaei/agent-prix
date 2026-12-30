// Adapted from AgentPet (EventSocketServerTests.swift, HookAndSenderTests.swift,
// AcceptErrorActionTests.swift)
// https://github.com/ntd4996/agentpet at 97d0553dd1f0779dfd06ad6fe11e8f0656150fec
// Copyright (c) 2026 Dat NT, MIT licence. See CREDITS.md.

import Foundation
@testable import RaceCore
import Testing

/// A server in its own folder, and the updates it received.
private final class TestServer {
    let folder = "/tmp/race-\(UUID().uuidString)"
    var path: String { folder + "/events.sock" }
    let server: UpdateServer
    private let stream: AsyncStream<ConnectorUpdate>
    private let continuation: AsyncStream<ConnectorUpdate>.Continuation

    init() {
        server = UpdateServer(path: folder + "/events.sock")
        (stream, continuation) = AsyncStream.makeStream()
    }

    deinit {
        server.stop()
        try? FileManager.default.removeItem(atPath: folder)
    }

    func start() throws {
        try server.start { [continuation] in continuation.yield($0) }
    }

    func next(_ count: Int) async -> [ConnectorUpdate] {
        var updates: [ConnectorUpdate] = []
        for await update in stream {
            updates.append(update)
            if updates.count == count { break }
        }
        return updates
    }

    func mode(of path: String) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int)
    }
}

private func event(_ session: String, _ kind: AgentEvent.Kind = .working) -> ConnectorUpdate {
    .agent(AgentEvent(agent: AgentID(service: .codex, session: session), kind: kind,
                      time: Date(timeIntervalSince1970: 123.456), projectFolder: "/p"))
}

@Suite(.timeLimit(.minutes(1))) struct UpdateServerTests {
    @Test func receivesUpdatesInOrder() async throws {
        let test = TestServer()
        try test.start()
        let sent = (0..<50).map { event("s\($0)") }
        for update in sent { #expect(UpdateSender.send([update], to: test.path)) }
        #expect(await test.next(50) == sent)
    }

    @Test func receivesSeveralUpdatesFromOneCall() async throws {
        let test = TestServer()
        try test.start()
        let sent = [event("a", .helperStarted(id: "h1")), .tank(Tank(account: AccountID(service: .codex)))]
        #expect(UpdateSender.send(sent, to: test.path))
        #expect(await test.next(2) == sent)
    }

    @Test func aSilentCallerDoesNotStopLaterOnes() async throws {
        let test = TestServer()
        try test.start()
        let silent = try #require(UnixSocket.connect(to: test.path))
        defer { close(silent) }
        #expect(UpdateSender.send([event("later")], to: test.path))
        #expect(await test.next(1) == [event("later")])
    }

    @Test func skipsLinesItCannotRead() throws {
        var data = Data("not json\n{\"agent\":{}}\n\n".utf8)
        data += try UpdateSender.encode([event("good")])
        #expect(UpdateServer.decode(data) == [event("good")])
    }

    @Test func otherUsersCannotOpenTheSocket() throws {
        let test = TestServer()
        // Also when the folder was open to everybody before.
        try FileManager.default.createDirectory(
            atPath: test.folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o777])
        try test.start()
        #expect(try test.mode(of: test.folder) == 0o700)
        #expect(try test.mode(of: test.path) == 0o600)
    }

    @Test func refusesAFolderThatIsALink() throws {
        let test = TestServer()
        let target = "/tmp/race-target-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: target, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(atPath: target) }
        try FileManager.default.createSymbolicLink(atPath: test.folder, withDestinationPath: target)
        #expect(throws: SocketError.unsafeFolder) { try test.start() }
    }

    @Test func aSecondAppDoesNotTakeOver() throws {
        let test = TestServer()
        try test.start()
        #expect(throws: SocketError.alreadyRunning) { try UpdateServer(path: test.path).start { _ in } }
    }

    @Test func preservesOrdinaryFilesAtStartAndStop() throws {
        let test = TestServer()
        let file = URL(filePath: test.path)
        let contents = Data("keep me".utf8)
        try test.start()
        try FileManager.default.removeItem(at: file)
        try contents.write(to: file)
        test.server.stop()
        #expect(try Data(contentsOf: file) == contents)
        #expect(throws: SocketError.pathOccupied(test.path)) { try test.start() }
        #expect(try Data(contentsOf: file) == contents)
    }

    @Test func foldersAndLinksAlsoBlockTheSocketPath() throws {
        let test = TestServer()
        let files = FileManager.default
        try files.createDirectory(atPath: test.path, withIntermediateDirectories: true)
        #expect(throws: SocketError.pathOccupied(test.path)) { try test.start() }
        try files.removeItem(atPath: test.path)
        try files.createSymbolicLink(atPath: test.path, withDestinationPath: "missing")
        #expect(throws: SocketError.pathOccupied(test.path)) { try test.start() }
        #expect(try files.destinationOfSymbolicLink(atPath: test.path) == "missing")
    }

    @Test func stoppingAnOldServerKeepsTheReplacementSocket() async throws {
        let test = TestServer()
        let old = UpdateServer(path: test.path)
        try old.start { _ in }
        try FileManager.default.removeItem(atPath: test.path)
        try test.start()
        old.stop()
        try #require(UpdateSender.send([event("replacement")], to: test.path))
        #expect(await test.next(1) == [event("replacement")])
    }

    @Test func simultaneousStartsKeepOneReachableListener() async throws {
        let test = TestServer()
        let servers = (0..<8).map { _ in UpdateServer(path: test.path) }
        defer { servers.forEach { $0.stop() } }
        let (stream, received) = AsyncStream<Int>.makeStream()
        let winners = try await withThrowingTaskGroup(of: Int?.self) { group in
            for (index, server) in servers.enumerated() {
                group.addTask {
                    do {
                        try server.start { _ in received.yield(index) }
                        return index
                    } catch SocketError.alreadyRunning { return nil }
                }
            }
            var started: [Int] = []
            for try await index in group {
                if let index { started.append(index) }
            }
            return started
        }
        try #require(winners.count == 1)
        try #require(UpdateSender.send([event("winner")], to: test.path))
        var iterator = stream.makeAsyncIterator()
        #expect(await iterator.next() == winners.first)
    }

    @Test func callbackCanStopBeforeTheNextUpdate() async throws {
        let test = TestServer()
        let (stream, received) = AsyncStream<ConnectorUpdate>.makeStream()
        try test.server.start { [weak server = test.server] update in
            server?.stop()
            received.yield(update)
        }
        try #require(UpdateSender.send([event("first"), event("second")], to: test.path))
        var iterator = stream.makeAsyncIterator()
        #expect(await iterator.next() == event("first"))
        test.server.stop() // Wait for the callback queue to drain.
        received.finish()
        #expect(await iterator.next() == nil)
        #expect(!FileManager.default.fileExists(atPath: test.path))
    }

    @Test func startsAgainAfterACrash() async throws {
        let test = TestServer()
        try FileManager.default.createDirectory(atPath: test.folder, withIntermediateDirectories: false)
        let abandoned = try UpdateServer.listen(at: test.path)
        close(abandoned.fd)
        try test.start()
        #expect(UpdateSender.send([event("a")], to: test.path))
        #expect(await test.next(1) == [event("a")])
    }

    @Test func aClosedAppLosesTheUpdateAndLeavesNoFile() throws {
        let test = TestServer()
        try test.start()
        test.server.stop()
        #expect(!UpdateSender.send([event("a")], to: test.path))
        #expect(try FileManager.default.contentsOfDirectory(atPath: test.folder).isEmpty)
    }

    @Test func refusesAPathThatIsTooLong() {
        let path = "/tmp/" + String(repeating: "x", count: 120)
        #expect(!UpdateSender.send([event("a")], to: path))
        #expect(throws: SocketError.pathTooLong) { try UpdateServer(path: path).start { _ in } }
    }

    @Test func anErrorThatStaysNeverUsesAWholeCore() {
        #expect(UpdateServer.action(forAcceptError: EAGAIN) == .wait)
        #expect(UpdateServer.action(forAcceptError: EINTR) == .retry)
        #expect(UpdateServer.action(forAcceptError: EMFILE) == .pause)
        #expect(UpdateServer.action(forAcceptError: 9999) == .pause)
        #expect(UpdateServer.action(forAcceptError: EBADF) == .stop)
    }
}
