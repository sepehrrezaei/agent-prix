import Foundation
import Network
import os
import RaceCore
import Testing
@testable import RaceConnectors

@Suite(.timeLimit(.minutes(1))) struct LocalModelsTests {
    private let now = Date(timeIntervalSince1970: 1_800_014_400)

    /// Answers by address and path, and remembers what was asked.
    private final class Net: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: (answers: [String: String](), asked: [String]()))

        var asked: [String] { state.withLock { $0.asked } }

        /// "refused", "failed", or a body. A number at the start is the status.
        func set(_ answers: [String: String]) { state.withLock { $0 = (answers, []) } }

        var http: LocalHTTP {
            LocalHTTP { [state] server, path in
                let question = "\(server.port)\(path)"
                let answer = state.withLock {
                    $0.asked.append(question)
                    return $0.answers[question] ?? $0.answers["\(server.port)"]
                }
                switch answer {
                case nil: return .answer(status: 404, body: Data())
                case "refused": return .refused
                case "failed": return .failed
                case let body?:
                    if let status = Int(body) { return .answer(status: status, body: Data()) }
                    return .answer(status: 200, body: Data(body.utf8))
                }
            }
        }
    }

    /// What the track shows after the updates.
    private func cars(_ store: RaceStore) -> [String: AgentState] {
        Dictionary(uniqueKeysWithValues: store.snapshot.agents.map { ($0.sessionName ?? "?", $0.state) })
    }

    private func poll(_ models: LocalModels, into store: inout RaceStore, after seconds: TimeInterval = 0) async {
        for update in await models.poll(now: now + seconds) { store.apply(update) }
    }

    @Test func contactsNothingBeforeAServerIsAdded() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        #expect(await models.poll(now: now).isEmpty)
        #expect(net.asked.isEmpty)

        models.use([.ollama])
        _ = await models.poll(now: now)
        #expect(net.asked == ["11434/api/ps"])
        models.use([])
        net.set([:])
        _ = await models.poll(now: now)
        #expect(net.asked.isEmpty)
    }

    @Test func showsOllamaModelsAsLoadedUntilItStops() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        var store = RaceStore()
        models.use([.ollama])
        net.set(["11434/api/ps": #"{"models":[{"name":"gemma4","size":1},{"name":"hf.co/me/tiny:Q4","size":1}]}"#])
        await poll(models, into: &store)
        #expect(cars(store) == ["gemma4": .loaded, "tiny:Q4": .loaded])
        #expect(store.snapshot.agents.allSatisfy { $0.hostApp?.name == "Ollama" })
        #expect(store.snapshot.tanks == [
            Tank(account: AccountID(service: .localModel, key: "ollama"), accountName: "Ollama", fuel: .noLimit)
        ])
        #expect(models.status(of: .ollama) == .running(models: 2, busySignal: .none))

        net.set(["11434/api/ps": #"{"models":[{"name":"gemma4"}]}"#])
        await poll(models, into: &store, after: 3)
        #expect(cars(store) == ["gemma4": .loaded])
        // Too slow once. That says nothing about its model.
        net.set(["11434": "failed"])
        await poll(models, into: &store, after: 6)
        #expect(cars(store) == ["gemma4": .loaded])

        net.set(["11434": "refused"])
        await poll(models, into: &store, after: 9)
        #expect(store.snapshot == RaceSnapshot())
        #expect(models.status(of: .ollama) == .notRunning)
    }

    @Test func switchingOffRemovesTheCar() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        var store = RaceStore()
        models.use([.ollama])
        net.set(["11434/api/ps": #"{"models":[{"name":"gemma4"}]}"#])
        await poll(models, into: &store)
        models.use([])
        await poll(models, into: &store, after: 3)
        #expect(store.snapshot == RaceSnapshot())
        #expect(models.status(of: .ollama) == nil)
    }

    @Test func readsOldAndNewLMStudio() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        models.use([.lmStudio])
        for answers in [
            ["1234/api/v1/models": """
                {"models":[{"type":"llm","key":"google/gemma","loaded_instances":[{"id":"a","config":{}}]},
                {"type":"llm","key":"other","loaded_instances":[]},
                {"type":"embedding","key":"nomic","loaded_instances":[{"id":"b"}]}]}
                """],
            // It answers questions that it does not know with an error and a 200.
            ["1234/api/v1/models": #"{"error":"Unexpected endpoint"}"#, "1234/api/v0/models": """
                {"object":"list","data":[{"id":"google/gemma","type":"vlm","state":"loaded"},
                {"id":"other","type":"llm","state":"not-loaded"}]}
                """],
        ] {
            net.set(answers)
            var store = RaceStore()
            await poll(models, into: &store)
            #expect(cars(store) == ["gemma": .loaded])
        }
        net.set(["1234": "401"])
        _ = await models.poll(now: now)
        #expect(models.status(of: .lmStudio) == .needsKey)
    }

    // MARK: Switching off while a question is open

    @Test func asksNothingMoreOfAServerThatWasSwitchedOff() async {
        let models = OSAllocatedUnfairLock<LocalModels?>(initialState: nil)
        let asked = OSAllocatedUnfairLock(initialState: [String]())
        let model = oneModel
        /// Switches off while this question is open.
        func connector(switchingOffDuring question: String, leaving servers: [LocalServer]) -> LocalModels {
            asked.withLock { $0 = [] }
            let new = LocalModels(http: LocalHTTP { server, path in
                asked.withLock { $0.append("\(server.port)\(path)") }
                if question == "\(server.port)\(path)" { models.withLock { $0 }?.use(servers) }
                switch path {
                case "/v1/models": return .answer(status: 200, body: Data(model.utf8))
                case "/props": return .answer(status: 200, body: Data(#"{"endpoint_slots":true}"#.utf8))
                default: return .answer(status: 200, body: Data(#"{"models":[]}"#.utf8))
                }
            })
            models.withLock { $0 = new }
            return new
        }

        // While the first server answers, the second one goes.
        let two = connector(switchingOffDuring: "11434/api/ps", leaving: [.ollama])
        two.use([.ollama, .llamaCpp])
        _ = await two.poll(now: now)
        #expect(asked.withLock { $0 } == ["11434/api/ps"])

        // Asking for slots would wake the model.
        let one = connector(switchingOffDuring: "8080/props", leaving: [])
        one.use([.llamaCpp])
        #expect(await one.poll(now: now).isEmpty)
        #expect(asked.withLock { $0 } == ["8080/v1/models", "8080/props"])
    }

    @Test func modelsWithTheSameShortNameStayApart() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        var store = RaceStore()
        models.use([.ollama])
        net.set(["11434/api/ps": #"{"models":[{"name":"team-a/foo"},{"name":"team-b/foo"},{"name":"foo"}]}"#])
        await poll(models, into: &store)
        #expect(store.snapshot.agents.map(\.sessionName) == ["foo", "foo", "foo"])
        #expect(!store.snapshot.agents.contains { $0.id.session.contains("team") })

        net.set(["11434/api/ps": #"{"models":[{"name":"team-b/foo"},{"name":"foo"}]}"#])
        await poll(models, into: &store, after: 3)
        #expect(store.snapshot.agents.count == 2)
    }

    @Test(arguments: ["failed", "503"])
    func aServerThatNeverAnswersLosesItsCars(answer: String) async {
        let net = Net()
        let models = LocalModels(http: net.http)
        var store = RaceStore()
        models.use([.ollama])
        let works = ["11434/api/ps": #"{"models":[{"name":"gemma4"}]}"#]
        net.set(works)
        await poll(models, into: &store)
        net.set(["11434": answer])
        for seconds in [3.0, 30] {
            await poll(models, into: &store, after: seconds)
            #expect(cars(store) == ["gemma4": .loaded])
            #expect(models.status(of: .ollama) == .running(models: 1, busySignal: .none))
        }
        await poll(models, into: &store, after: 33)
        #expect(store.snapshot == RaceSnapshot())
        #expect(models.status(of: .ollama) == .notAnswering)

        net.set(works)
        await poll(models, into: &store, after: 36)
        #expect(cars(store) == ["gemma4": .loaded])
        #expect(store.snapshot.tanks.count == 1)
        // The next failure gets the same patience again.
        net.set(["11434": answer])
        await poll(models, into: &store, after: 39)
        #expect(cars(store) == ["gemma4": .loaded])
    }

    @Test func aServerThatNeverAnsweredIsNotLookedForForever() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        models.use([.ollama])
        net.set(["11434": "503"])
        _ = await models.poll(now: now)
        #expect(models.status(of: .ollama) == nil)
        _ = await models.poll(now: now + 30)
        #expect(models.status(of: .ollama) == .notAnswering)
    }

    private let oneModel = #"{"data":[{"id":"../models/Llama-3.gguf","owned_by":"llamacpp"}]}"#

    @Test func llamaCppDrivesWhileItIsBusy() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        var store = RaceStore()
        models.use([.llamaCpp])
        for (busy, state) in [(true, AgentState.working), (false, .loaded), (true, .working)] {
            net.set([
                "8080/v1/models": oneModel, "8080/props": #"{"is_sleeping":false,"endpoint_slots":true}"#,
                "8080/slots": #"[{"id":0,"is_processing":false},{"id":1,"is_processing":\#(busy),"prompt":"private"}]"#,
            ])
            await poll(models, into: &store)
            #expect(cars(store) == ["Llama-3": state])
        }
        #expect(models.status(of: .llamaCpp) == .running(models: 1, busySignal: .reportedButKeepsAwake))
    }

    /// Asking for slots wakes a model and keeps it from going to sleep.
    @Test func letsLlamaCppSleep() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        var store = RaceStore()
        models.use([.llamaCpp])
        net.set([
            "8080/v1/models": oneModel, "8080/props": #"{"endpoint_slots":true,"endpoint_metrics":true}"#,
            "8080/metrics": "# HELP llamacpp:requests_processing x\nllamacpp:requests_processing 1\n",
        ])
        await poll(models, into: &store)
        #expect(cars(store) == ["Llama-3": .working])
        #expect(!net.asked.contains("8080/slots"))
        #expect(models.status(of: .llamaCpp) == .running(models: 1, busySignal: .reported))

        net.set(["8080/v1/models": oneModel, "8080/props": #"{"is_sleeping":true,"endpoint_slots":true}"#])
        await poll(models, into: &store, after: 3)
        #expect(cars(store).isEmpty)
        #expect(!net.asked.contains("8080/slots"))
    }

    @Test func neverMakesLlamaCppLoadAModel() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        var store = RaceStore()
        models.use([.llamaCpp])
        net.set([
            "8080/v1/models": """
                {"data":[{"id":"org/a:Q4","status":{"value":"loaded"}},{"id":"b","status":{"value":"unloaded"}},
                {"id":"c","status":{"value":"sleeping"}}]}
                """,
            "8080/props?autoload=false&model=org%2Fa%3AQ4": #"{"endpoint_slots":true}"#,
            "8080/slots?autoload=false&model=org%2Fa%3AQ4": #"[{"is_processing":true}]"#,
        ])
        await poll(models, into: &store)
        #expect(cars(store) == ["a:Q4": .working])
        #expect(net.asked.count == 3)
    }

    @Test func withoutABusySignalLlamaCppIsLoaded() async {
        let net = Net()
        let models = LocalModels(http: net.http)
        var store = RaceStore()
        models.use([.llamaCpp])
        net.set(["8080/v1/models": oneModel, "8080/props": #"{"endpoint_slots":false}"#])
        await poll(models, into: &store)
        #expect(cars(store) == ["Llama-3": .loaded])
        #expect(models.status(of: .llamaCpp) == .running(models: 1, busySignal: .none))
    }

    @Test func findsOutWhatAnswersAtAnotherAddress() async throws {
        let net = Net()
        let models = LocalModels(http: net.http)
        let server = try #require(LocalServer(address: "localhost:9000"))
        models.use([server])
        var store = RaceStore()
        // A server that lists models, but does not say which are loaded.
        net.set(["9000/v1/models": #"{"data":[{"id":"some-model","owned_by":"me"}]}"#])
        await poll(models, into: &store)
        #expect(store.snapshot == RaceSnapshot())
        #expect(models.status(of: server) == .unknown)

        net.set(["9000/v1/models": oneModel, "9000/props": #"{"endpoint_slots":false}"#])
        await poll(models, into: &store, after: 3)
        #expect(cars(store) == ["Llama-3": .loaded])
        #expect(store.snapshot.tanks.map(\.accountName) == ["localhost:9000"])
    }

    // MARK: Real connections

    /// Answers every question with the same text.
    private func listen(_ answer: String, onQuestion: @escaping @Sendable () -> Void = {}) async throws
        -> (NWListener, LocalServer) {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { connection in
            onQuestion()
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                connection.send(content: Data(answer.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        listener.start(queue: .global())
        while (listener.port?.rawValue ?? 0) == 0 || listener.state != .ready {
            try await Task.sleep(for: .milliseconds(10))
        }
        let port = try #require(listener.port?.rawValue)
        return (listener, try #require(LocalServer(address: "localhost:\(port)")))
    }

    @Test func asksARealServerAndFollowsNoRedirect() async throws {
        let wasAsked = OSAllocatedUnfairLock(initialState: false)
        let (target, targetServer) = try await listen(
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nhi",
            onQuestion: { wasAsked.withLock { $0 = true } })
        defer { target.cancel() }
        let (redirect, redirectServer) = try await listen(
            "HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:\(targetServer.port)/\r\nContent-Length: 0\r\n"
                + "Connection: close\r\n\r\n")
        defer { redirect.cancel() }

        guard case .answer(302, _) = await LocalHTTP.live.get(redirectServer, "/") else {
            Issue.record("Expected the redirect itself")
            return
        }
        #expect(!wasAsked.withLock { $0 })
        #expect(await LocalHTTP.live.get(targetServer, "/") == .answer(status: 200, body: Data("hi".utf8)))
    }

    @Test func aServerThatDoesNotRunIsNoError() async throws {
        // Nothing listens at this port, which is reserved.
        let server = try #require(LocalServer(address: "localhost:1"))
        #expect(await LocalHTTP.live.get(server, "/") == .refused)
    }
}
