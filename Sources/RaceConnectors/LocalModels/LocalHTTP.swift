import Foundation
import RaceCore

/// Asks a server on this Mac.
struct LocalHTTP: Sendable {
    enum Reply: Equatable, Sendable {
        /// Nothing listens there.
        case refused
        /// It did not answer in time, or broke off.
        case failed
        case answer(status: Int, body: Data)
    }

    /// The path holds the query too.
    var get: @Sendable (LocalServer, String) async -> Reply

    static let live: LocalHTTP = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 2
        configuration.timeoutIntervalForResource = 4
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        // A proxy would take the question off this Mac.
        configuration.connectionProxyDictionary = [:]
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        return LocalHTTP { server, path in
            guard let url = URL(string: "http://localhost:\(server.port)\(path)") else { return .failed }
            do {
                let (body, response) = try await session.data(from: url)
                guard let response = response as? HTTPURLResponse else { return .failed }
                return .answer(status: response.statusCode, body: body)
            } catch let error as URLError where error.code == .cannotConnectToHost {
                return .refused
            } catch {
                return .failed
            }
        }
    }()
}

/// A redirect could lead to another computer.
private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
