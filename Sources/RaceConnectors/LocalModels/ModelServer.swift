import CryptoKit
import Foundation
import RaceCore

/// A model in the memory of a server.
struct LoadedModel: Hashable {
    /// The short name, for people. Two models can share it.
    var name: String
    /// Different for every model. It is saved with the time worked, so it holds
    /// no folder.
    var key: String
    /// Nil when the server does not say.
    var isBusy: Bool?

    /// Some servers name a model by its file or by its place on a website.
    init(id: String, isBusy: Bool? = nil) {
        let last = (id as NSString).lastPathComponent
        name = last.lowercased().hasSuffix(".gguf") ? String(last.dropLast(5)) : last
        let mark = SHA256.hash(data: Data(id.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        key = name == id ? id : "\(name)-\(mark)"
        self.isBusy = isBusy
    }
}

/// The programs whose answers we can read. They may hold private text, such as
/// a prompt. Only the fields named here are taken from an answer.
enum ModelServer: CaseIterable {
    case ollama, lmStudio, llamaCpp

    enum Finding: Equatable {
        case refused
        case failed
        case needsKey
        /// The answer is not from this program.
        case other
        case models([LoadedModel], LocalServerStatus.BusySignal)
    }

    /// The program that belongs to a well-known port. Nil for other ports.
    init?(_ server: LocalServer) {
        switch server {
        case .ollama: self = .ollama
        case .lmStudio: self = .lmStudio
        case .llamaCpp: self = .llamaCpp
        default: return nil
        }
    }

    func look(at server: LocalServer, with http: LocalHTTP) async -> Finding {
        switch self {
        case .ollama: await ollama(server, http)
        case .lmStudio: await lmStudio(server, http)
        case .llamaCpp: await llamaCpp(server, http)
        }
    }

    // MARK: Ollama, https://docs.ollama.com/api/ps

    private struct OllamaModels: Decodable {
        struct Model: Decodable { var name: String }
        var models: [Model]
    }

    private func ollama(_ server: LocalServer, _ http: LocalHTTP) async -> Finding {
        await http.read(OllamaModels.self, "/api/ps", from: server) {
            .models($0.models.map { LoadedModel(id: $0.name) }, .none)
        }
    }

    // MARK: LM Studio, https://lmstudio.ai/docs/developer/rest

    private struct LMStudioModels: Decodable {
        struct Instance: Decodable {}
        struct Model: Decodable {
            var type: String
            var key: String
            var loaded_instances: [Instance]
        }
        var models: [Model]
    }

    /// Before the first version of its new interface.
    private struct OldLMStudioModels: Decodable {
        struct Model: Decodable {
            var id: String
            var type: String
            var state: String
        }
        var data: [Model]
    }

    private func lmStudio(_ server: LocalServer, _ http: LocalHTTP) async -> Finding {
        // An embedding model does no work that people wait for.
        let finding: Finding = await http.read(LMStudioModels.self, "/api/v1/models", from: server) {
            .models(
                $0.models.filter { !$0.loaded_instances.isEmpty && !$0.type.hasPrefix("embedding") }
                    .map { LoadedModel(id: $0.key) }, .none)
        }
        guard finding == .other else { return finding }
        return await http.read(OldLMStudioModels.self, "/api/v0/models", from: server) {
            .models(
                $0.data.filter { $0.state == "loaded" && !$0.type.hasPrefix("embedding") }
                    .map { LoadedModel(id: $0.id) }, .none)
        }
    }

    // MARK: llama.cpp, https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md

    private struct LlamaModels: Decodable {
        struct Status: Decodable { var value: String }
        struct Model: Decodable {
            var id: String
            var owned_by: String?
            /// Only from a server that loads several models.
            var status: Status?
        }
        var data: [Model]
    }

    private struct LlamaProperties: Decodable {
        var is_sleeping: Bool?
        var endpoint_slots: Bool?
        var endpoint_metrics: Bool?
    }

    private struct LlamaSlot: Decodable { var is_processing: Bool }

    private func llamaCpp(_ server: LocalServer, _ http: LocalHTTP) async -> Finding {
        var list: [LlamaModels.Model] = []
        let finding: Finding = await http.read(LlamaModels.self, "/v1/models", from: server) {
            guard $0.data.contains(where: { $0.owned_by == "llamacpp" || $0.status != nil }) else { return .other }
            list = $0.data
            return .models([], .none)
        }
        guard case .models = finding else { return finding }

        var models: [LoadedModel] = []
        var signal = LocalServerStatus.BusySignal.reported
        for model in list where model.status == nil || model.status?.value == "loaded" {
            // Never let a question load a model.
            let query = model.status == nil ? "" : "?autoload=false&model=\(Self.encoded(model.id))"
            guard case .answer(200, let body) = await http.get(server, "/props" + query),
                  let properties = try? JSONDecoder().decode(LlamaProperties.self, from: body) else {
                models.append(LoadedModel(id: model.id))
                signal = .none
                continue
            }
            // Then it is no longer in memory.
            if properties.is_sleeping == true { continue }
            var isBusy: Bool?
            if properties.endpoint_metrics == true {
                isBusy = await busyFromMetrics(server, http, query)
            } else if properties.endpoint_slots != false {
                isBusy = await busyFromSlots(server, http, query)
                if isBusy != nil, signal == .reported { signal = .reportedButKeepsAwake }
            }
            if isBusy == nil { signal = .none }
            models.append(LoadedModel(id: model.id, isBusy: isBusy))
        }
        return .models(models, signal)
    }

    /// The better way, because this does not count as use of the model.
    private func busyFromMetrics(_ server: LocalServer, _ http: LocalHTTP, _ query: String) async -> Bool? {
        guard case .answer(200, let body) = await http.get(server, "/metrics" + query) else { return nil }
        for line in String(decoding: body, as: UTF8.self).split(separator: "\n") {
            let parts = line.split(separator: " ")
            if parts.count == 2, parts[0] == "llamacpp:requests_processing" { return Double(parts[1]).map { $0 > 0 } }
        }
        return nil
    }

    private func busyFromSlots(_ server: LocalServer, _ http: LocalHTTP, _ query: String) async -> Bool? {
        guard case .answer(200, let body) = await http.get(server, "/slots" + query),
              let slots = try? JSONDecoder().decode([LlamaSlot].self, from: body) else { return nil }
        return slots.contains(where: \.is_processing)
    }

    private static func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }
}

private extension LocalHTTP {
    func read<Value: Decodable>(
        _ type: Value.Type, _ path: String, from server: LocalServer, _ finding: (Value) -> ModelServer.Finding
    ) async -> ModelServer.Finding {
        switch await get(server, path) {
        case .refused: return .refused
        case .failed: return .failed
        case .answer(401, _), .answer(403, _): return .needsKey
        // llama.cpp says this while it loads its model.
        case .answer(503, _): return .failed
        case .answer(200, let body):
            return (try? JSONDecoder().decode(type, from: body)).map(finding) ?? .other
        case .answer: return .other
        }
    }
}
