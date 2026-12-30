import Foundation
import RaceCore

/// Reads the limits of the Codex account from the Codex app server.
///
/// Codex does the signing in. We never see a password or token.
public struct CodexLimits: PollConnector {
    public let service = ServiceID.codex
    public let pollInterval = Duration.seconds(300)

    private let finder: CommandFinder
    private let locate: @Sendable (CommandFinder) async -> String?
    private let timeLimit: Duration

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.init(finder: CommandFinder(environment: environment), timeLimit: .seconds(15)) { finder in
            let inApps = ["/Applications", "\(finder.home)/Applications"].flatMap { folder in
                [
                    "\(folder)/ChatGPT.app/Contents/Resources/codex",
                    "\(folder)/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
                    "\(folder)/Codex.app/Contents/Resources/codex",
                ]
            }
            return await finder.find("codex", apps: inApps)
        }
    }

    init(finder: CommandFinder, timeLimit: Duration, locate: @escaping @Sendable (CommandFinder) async -> String?) {
        self.finder = finder
        self.timeLimit = timeLimit
        self.locate = locate
    }

    public func poll(now: Date) async -> [ConnectorUpdate] {
        let account = AccountID(service: service)
        guard let executable = await locate(finder) else {
            return [finder.hasSettings(of: .codex) ? .tank(Tank(account: account)) : .noTank(account)]
        }
        return [.tank(await tank(from: executable, now: now) ?? Tank(account: account))]
    }

    private func tank(from executable: String, now: Date) async -> Tank? {
        let server = Command(
            executable: executable,
            arguments: ["-s", "read-only", "-a", "never", "app-server"],
            environment: await finder.environment(for: executable),
            folder: FileManager.default.temporaryDirectory,
            timeLimit: timeLimit)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let hello = """
            {"id":1,"method":"initialize","params":\
            {"clientInfo":{"name":"\(AppIdentity.slug)","version":"\(version)"}}}
            """
        return await server.talk(first: hello) { CodexMessage.answer(to: $0, now: now) }
    }
}

/// The talk with the app server: say hello, then ask for the limits.
enum CodexMessage {
    private struct Header: Decodable {
        var id: Int?
        /// Only on news and questions from the server. We answer neither.
        var method: String?
    }

    private struct Response<Result: Decodable>: Decodable {
        var result: Result?
    }

    /// The answer also holds an email address, which we do not read.
    private struct AccountResult: Decodable {
        struct Account: Decodable { var type: String }
        var account: Account?
    }

    static func answer(to line: Data, now: Date) -> Command.Step<Tank> {
        let decoder = JSONDecoder()
        // Codex versions differ in how they write names.
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let header = try? decoder.decode(Header.self, from: line), header.method == nil else { return .wait }

        let account = AccountID(service: .codex)
        switch header.id {
        case 1:
            return .send("""
                {"method":"initialized","params":{}}
                {"id":2,"method":"account/rateLimits/read","params":{}}
                """)
        case 2:
            if let limits = try? decoder.decode(Response<CodexRateLimits>.self, from: line).result {
                return .finish(limits.tank(account: account, now: now))
            }
            // An account that pays per use has no limits to read.
            return .send(#"{"id":3,"method":"account/read","params":{}}"#)
        case 3:
            let type = try? decoder.decode(Response<AccountResult>.self, from: line).result?.account?.type
            let paysPerUse = type?.lowercased() == "apikey"
            return .finish(Tank(
                account: account, fuel: paysPerUse ? .payPerUse : .unknown, updatedAt: paysPerUse ? now : nil))
        default:
            return .wait
        }
    }
}
