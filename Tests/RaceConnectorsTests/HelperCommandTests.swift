import Foundation
import RaceConnectors
import RaceCore
import Testing

@Suite struct HelperCommandTests {
    @Test func readsItsArguments() throws {
        let command = try #require(HelperCommand(arguments: ["--later-option", "--service", "codex"]))
        #expect(command.service == .codex)
        #expect(command.socketPath == SocketLocation.standard)
        #expect(HelperCommand(arguments: ["--socket", "/tmp/x"]) == nil)
        #expect(HelperCommand(arguments: ["--service"]) == nil)
    }

    /// From a hook's data to the app, with the question text gone.
    @Test(.timeLimit(.minutes(1))) func passesAnEventToTheApp() async throws {
        let folder = "/tmp/race-\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: folder) }
        let server = UpdateServer(path: folder + "/events.sock")
        defer { server.stop() }
        let (stream, continuation) = AsyncStream<ConnectorUpdate>.makeStream()
        try server.start { continuation.yield($0) }

        let command = try #require(HelperCommand(
            arguments: ["--service", "sample", "--socket", folder + "/events.sock"]))
        let now = Date(timeIntervalSince1970: 1_000)
        let payload = Data(#"{"session":"a","event":"ask","question":"Delete the secret file?"}"#.utf8)
        #expect(command.run(input: HookInput(payload: payload, receivedAt: now), connectors: [SampleConnector()]))

        let received = await stream.first { _ in true }
        #expect(received == .agent(AgentEvent(
            agent: AgentID(service: ServiceID(rawValue: "sample"), session: "a"), kind: .needsYou, time: now)))
    }
}
