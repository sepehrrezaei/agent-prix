import Foundation
import RaceCore

extension HookSetup: ServiceSetup {
    public var service: ServiceID { plan.service }
    public var usesStatusLine: Bool { plan.usesStatusLine }
    public var canRemove: Bool { filesToClean.contains(where: mayHoldOurs) }

    public var remark: SetupRemark? {
        guard service == .claudeCode else { return nil }
        let broken = files.filter { file in (try? read(file)).map { !StatusLine.isReadable($0.settings) } ?? false }
        if !broken.isEmpty {
            let words = "Connected, but the status line in \(broken.map(\.pathForPeople).formatted()) cannot run. "
                + "A part of it is missing or there twice, so put it right by hand"
            return SetupRemark(words, stopsNews: false)
        }
        let off = files.filter { (try? read($0))?.settings["disableAllHooks"] == .scalar("true") }
        if off.isEmpty { return nil }
        let words = "Connected, but Claude Code has all hooks switched off in "
            + "\(off.map(\.pathForPeople).formatted()), so it tells us nothing. That is “disableAllHooks”"
        return SetupRemark(words, stopsNews: true)
    }

    public func connect() throws { try connect(helper: HelperLink.bundledIfThere()) }

    public func backupItems() throws -> [BackupItem] {
        try filesToBackUp.map { BackupItem(service: service, file: $0, data: try data(of: $0)) }
    }

    public func changes() throws -> [FileChange] {
        try files.map { file in
            let old = try read(file)
            // Our old hooks are taken out first, so they count as new here. A
            // comparison with them could show a line of the user that moved.
            guard let new = plan.adding(command: command, to: old.settings),
                  let others = plan.removing(from: old.settings) else { throw Problem.unreadable(file) }
            let isComplete = plan.isComplete(in: old.settings, command: command)
            return FileChange(
                file: file, isNew: old.data == nil,
                addedLines: isComplete ? [] : Self.addedLines(from: others, to: new),
                replacedHooks: isComplete ? [] : plan.eventsWithOurs(in: old.settings))
        }
    }

    /// Both in the same layout, so only new lines differ. A comma after an old
    /// line does not make it new.
    private static func addedLines(from old: JSONText, to new: JSONText) -> [String] {
        func lines(_ settings: JSONText) -> [String] {
            String(decoding: settings.data, as: UTF8.self).split(separator: "\n").map(String.init)
        }
        func withoutComma(_ line: String) -> String { line.hasSuffix(",") ? String(line.dropLast()) : line }
        // A wrapper is one JSON string containing the user's entire command.
        // Diff a display-only copy so that text never reaches the preview.
        var preview = new
        if var line = preview["statusLine"], let command = line["command"]?.text,
           let original = StatusLine.unwrapped(command), !original.isEmpty,
           let start = command.firstIndex(of: "\n") {
            line["command"] = .string(String(command[...start]) + "[existing command hidden]\n}")
            preview["statusLine"] = line
        }
        let after = lines(preview)
        return after.map(withoutComma).difference(from: lines(old).map(withoutComma)).insertions.map { change in
            guard case .insert(let offset, _, _) = change else { return "" }
            return after[offset]
        }
    }

    public func places() async -> Set<SetupPlace> {
        let (command, apps) = switch service {
        case .claudeCode: ("claude", ["Claude.app"])
        case .codex: ("codex", ["ChatGPT.app", "Codex.app"])
        case .antigravity: ("agy", ["Antigravity.app", "Gemini.app"])
        default: ("", [String]())
        }
        let finder = CommandFinder()
        var places: Set<SetupPlace> = []
        if await finder.find(command) != nil { places.insert(.terminal) }
        let folders = ["/Applications", "\(finder.home)/Applications"]
        if folders.contains(where: { folder in
            apps.contains { FileManager.default.fileExists(atPath: "\(folder)/\($0)") }
        }) { places.insert(.desktopApp) }
        return places
    }
}

extension HookSetup.Problem: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unreadable(let file):
            "Cannot read \(file.pathForPeople), so nothing was changed."
        case .changedMeanwhile(let file):
            "Another program changed \(file.pathForPeople) at the same moment. Try again."
        case .cannotGoBack(let file):
            "We could not make sure that \(file.pathForPeople) can get back exactly as it is, so nothing was changed."
        case .changedStatusLine(let file):
            "The status line in \(file.pathForPeople) was changed by hand, so it stays. "
                + "Take the part with “\(HelperLink.fileName)” out of it yourself."
        case .cannotWrite(let file):
            "Cannot change \(file.pathForPeople), so it stays as it was. Check that the file and its folder "
                + "are not locked, and try again."
        case .helperIsMissing:
            "This copy of the app has no helper, so agents could not reach it, and nothing was changed. "
                + "Install the app first, and connect your agents there."
        case .placeIsTaken(let file):
            "\(file.pathForPeople) is not from this app, so nothing was changed. Move it away and try again."
        }
    }
}
