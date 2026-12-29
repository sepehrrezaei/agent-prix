import Foundation
import RaceCore
import Testing

/// The smallest connector that does both jobs. It shows that the contract can
/// be met, and tested, without any screen code.
struct SampleConnector: PushConnector, PollConnector {
    let service = ServiceID(rawValue: "sample")
    let pollInterval = Duration.seconds(60)

    private struct Payload: Decodable {
        var session: String
        var event: String
        var folder: String?
    }

    func updates(from input: HookInput) -> [ConnectorUpdate] {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: input.payload) else { return [] }
        let kind: AgentEvent.Kind
        switch payload.event {
        case "start": kind = .working
        case "ask": kind = .needsYou
        default: return []
        }
        return [.agent(AgentEvent(
            agent: AgentID(service: service, session: payload.session),
            kind: kind,
            time: input.receivedAt,
            projectFolder: payload.folder,
            process: input.process
        ))]
    }

    func poll(now: Date) async -> [ConnectorUpdate] {
        [.tank(Tank(account: AccountID(service: service), fuel: .payPerUse, updatedAt: now))]
    }
}

@Suite struct SampleConnectorTests {
    private let connector = SampleConnector()
    private let now = Date(timeIntervalSince1970: 1_000)
    private let process = RunningProcess(id: 42, startedAt: Date(timeIntervalSince1970: 900))

    private func updates(_ json: String) -> [ConnectorUpdate] {
        connector.updates(from: HookInput(payload: Data(json.utf8), process: process, receivedAt: now))
    }

    @Test func turnsAHookIntoAnEvent() {
        let result = updates(#"{"session":"a","event":"start","folder":"/work/shop"}"#)
        #expect(result == [.agent(AgentEvent(
            agent: AgentID(service: ServiceID(rawValue: "sample"), session: "a"),
            kind: .working, time: now, projectFolder: "/work/shop", process: process
        ))])
    }

    @Test(arguments: ["", "not json", #"{"session":"a","event":"something new"}"#])
    func ignoresInputItDoesNotKnow(json: String) {
        #expect(updates(json).isEmpty)
    }

    @Test func questionTextDoesNotSurvive() throws {
        let result = updates(#"{"session":"a","event":"ask","question":"Delete the secret file?"}"#)
        #expect(result.count == 1)
        let sent = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
        #expect(!sent.contains("secret"))
    }

    @Test func reportsATankWhenAsked() async {
        #expect(await connector.poll(now: now) == [
            .tank(Tank(account: AccountID(service: ServiceID(rawValue: "sample")), fuel: .payPerUse, updatedAt: now)),
        ])
    }
}
