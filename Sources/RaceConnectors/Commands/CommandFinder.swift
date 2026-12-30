import Foundation

/// Finds a command line tool. A Mac app does not get the PATH that people have
/// in Terminal, so this also looks where such tools are usually installed.
struct CommandFinder: Sendable {
    var environment = ProcessInfo.processInfo.environment
    var home = NSHomeDirectory()
    /// Asked only when the tool is nowhere else, or is a script.
    var shellFolders: @Sendable () async -> [String] = { await LoginShell.shared.folders() }

    /// - Parameter apps: Full paths inside apps that bring the tool along.
    func find(_ name: String, apps: [String] = []) async -> String? {
        let candidates = folders.map { "\($0)/\(name)" } + apps
        if let found = candidates.first(where: isProgram) { return found }
        return await shellFolders().map { "\($0)/\(name)" }.first(where: isProgram)
    }

    /// Whether the service was ever used here, as on the connect page. Its
    /// command alone does not tell: a desktop app may come without one, and a
    /// busy Mac may not find it in time. "Unknown" for a service that is not on
    /// this Mac would only look broken.
    func hasSettings(of plan: HookPlan) -> Bool {
        !plan.files(home: URL(filePath: home, directoryHint: .isDirectory), environment: environment).isEmpty
    }

    /// The environment to run a tool in. A script needs another program, such
    /// as `node`, which may be in a folder that only the shell knows. The
    /// shell's folders come first, in its order, so the script gets the same one
    /// as in Terminal, even when another copy is beside the script.
    func environment(for executable: String) async -> [String: String] {
        var result = environment
        let own = (executable as NSString).deletingLastPathComponent
        let fromShell = isScript(executable) ? await shellFolders() : []
        result["PATH"] = (fromShell + [own] + folders).joined(separator: ":")
        return result
    }

    private func isScript(_ path: String) -> Bool {
        guard let file = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? file.close() }
        return (try? file.read(upToCount: 2)) == Data("#!".utf8)
    }

    private var folders: [String] {
        let fromPath = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        let usual = [
            "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin",
            "\(home)/.bun/bin", "\(home)/.volta/bin", "\(home)/.cargo/bin", "\(home)/.asdf/shims",
            "\(home)/.local/share/mise/shims", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ]
        var seen: Set<String> = []
        return (fromPath + usual).filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    private func isProgram(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return path.hasPrefix("/") && FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
            && !isFolder.boolValue && FileManager.default.isExecutableFile(atPath: path)
    }
}

/// The PATH from the user's shell settings. Asked until there is an answer, and
/// then never again, because starting a shell can be slow.
actor LoginShell {
    static let shared = LoginShell { await askForFolders() }
    private let ask: @Sendable () async -> [String]
    private var answer: Task<[String], Never>?

    init(ask: @escaping @Sendable () async -> [String]) {
        self.ask = ask
    }

    func folders() async -> [String] {
        if let answer { return await answer.value }
        let task = Task { [ask] in await ask() }
        answer = task
        let folders = await task.value
        // The Mac may only have been busy, so the next poll asks again.
        if folders.isEmpty, answer == task { answer = nil }
        return folders
    }

    /// Finder does not inherit exported settings folders from a terminal.
    /// Ask for only these paths, ignoring text printed by shell startup files.
    static func settingsFolders(environment: [String: String]) async -> [String: String]? {
        let keys = ["CLAUDE_CONFIG_DIR", "CODEX_HOME"].filter { environment[$0] == nil }
        guard !keys.isEmpty else { return [:] }
        let marker = UUID().uuidString
        let script = keys.map { key in
            "printf '\\n\(marker)\(key)='; /usr/bin/printenv \(key) || true"
        }.joined(separator: "; ") + "; printf '\\n'"
        let command = Command(
            executable: environment["SHELL"] ?? "/bin/zsh", arguments: ["-l", "-i", "-c", script],
            environment: environment, folder: FileManager.default.temporaryDirectory, timeLimit: .seconds(5))
        guard let data = await command.output(), let output = String(data: data, encoding: .utf8) else { return nil }
        var result: [String: String] = [:]
        for key in keys {
            let prefix = marker + key + "="
            guard let line = output.split(separator: "\n").last(where: { $0.hasPrefix(prefix) }) else { return nil }
            let path = String(line.dropFirst(prefix.count))
            if path.hasPrefix("/") || path.hasPrefix("~/") { result[key] = path }
        }
        return result
    }

    private static func askForFolders() async -> [String] {
        let environment = ProcessInfo.processInfo.environment
        // A mark, because shell settings may print text of their own.
        let mark = "PATH-IS:"
        let command = Command(
            executable: environment["SHELL"] ?? "/bin/zsh",
            arguments: ["-l", "-i", "-c", "printf '\\n\(mark)%s\\n' \"$PATH\""],
            environment: environment, folder: FileManager.default.temporaryDirectory, timeLimit: .seconds(5))
        let output = String(decoding: await command.output() ?? Data(), as: UTF8.self)
        guard let line = output.split(separator: "\n").last(where: { $0.hasPrefix(mark) }) else { return [] }
        return line.dropFirst(mark.count).split(separator: ":").map(String.init)
    }
}
