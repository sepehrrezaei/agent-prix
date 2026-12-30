import Foundation
import RaceCore

/// For people who add the lines themselves. We then only read their files.
extension HookSetup {
    public func stepsByHand() throws -> HandGuide {
        var guide = HandGuide(steps: try files.flatMap { try stepsByHand(for: $0) })
        if plan.usesStatusLine {
            for file in files { guide.ownCommands[file] = StatusLine.own(in: try read(file).settings) }
        }
        return guide
    }

    private func stepsByHand(for file: URL) throws -> [HandStep] {
        let (data, settings) = try read(file)
        guard let wanted = plan.adding(command: command, to: settings), let hooks = wanted[plan.root] else {
            throw Problem.unreadable(file)
        }
        if hasOldLines(settings) {
            return [HandStep(file: file, place: "There are lines of an older version of this app in this file. "
                + "They have to go first: open Settings, choose Teams, and then “Remove connections”. That takes out "
                + "the lines of every agent, not only of this one. Then come back and press “Check”.")]
        }
        guard data?.isEmpty == false else {
            let folder = file.deletingLastPathComponent().path(percentEncoded: false)
            let place = data != nil ? "Put this text into the empty file:"
                : FileManager.default.fileExists(atPath: folder) ? "Make this file, with this text:"
                : "Make this file, with this text. Its folder is not there yet, so make that first:"
            return [HandStep(file: file, place: place, text: Self.text(wanted.data))]
        }

        var steps: [HandStep] = []
        func add(_ place: String, _ text: String) {
            steps.append(HandStep(file: file, place: place, text: text))
        }
        func member(_ key: String, _ value: JSONText, indent: String) -> String {
            "\(indent)\(JSONText.quoted(key)): \(value.written(indent: indent))"
        }
        let comma = "If there is something before it, put a comma in between."
        if let own = settings[plan.root] {
            let missing = missingEvents(in: settings)
            let new = missing.filter { own[$0] == nil }
            if !new.isEmpty {
                let lines = new.map { member($0, .array([plan.entry($0, command: command)]), indent: "    ") }
                add("At the end inside “\(plan.root)”, before its last }. \(comma)", lines.joined(separator: ",\n"))
            }
            for event in missing where own[event] != nil {
                let entry = plan.entry(event, command: command).written(indent: "      ")
                add("In “\(plan.root)”, at the end of the list of “\(event)”, before its last ]. \(comma)",
                    "      " + entry)
            }
        } else {
            add("At the end of the file, before the last }. \(comma)", member(plan.root, hooks, indent: "  "))
        }

        guard plan.usesStatusLine, let line = wanted["statusLine"], line != settings["statusLine"] else { return steps }
        if settings["statusLine"] == nil {
            add("At the end of the file, before the last }. \(comma)", member("statusLine", line, indent: "  "))
        } else {
            // Never the user's own command, because it can hold private text.
            let (before, after) = StatusLine.around(command)
            if hasNoEnd(settings) {
                add("In “statusLine”, at the end of the command, right before its last quote:",
                    JSONText.escaped(after))
            } else {
                add("In “statusLine”, at the start of your own command, right behind its first quote:",
                    JSONText.escaped(before))
                add("At the end of the same command, right before its last quote:", JSONText.escaped(after))
            }
        }
        return steps
    }

    /// What is still wrong, or nothing if all is well. It changes no settings
    /// file, only the link to the helper and our notes, in our own folders.
    public func checkByHand(_ guide: HandGuide?) throws -> [String] {
        try checkByHand(guide, helper: HelperLink.bundledIfThere())
    }

    public func problemsByHand(_ guide: HandGuide?) throws -> [String] {
        try files.compactMap { try problemByHand(in: $0, own: guide?.ownCommands[$0]) }
    }

    func checkByHand(_ guide: HandGuide?, helper: URL) throws -> [String] {
        let problems = try problemsByHand(guide)
        guard problems.isEmpty else { return problems }
        try link.update(to: helper)
        // So that removing finds them, however the app is started then.
        for file in files where note(of: file).load() == nil {
            let path = file.path(percentEncoded: false)
            try note(of: file).save(ConnectionNote(path: path, isNew: false, emptyPlaces: []))
        }
        return []
    }

    private func problemByHand(in file: URL, own: String?) throws -> String? {
        let name = file.pathForPeople
        guard let data = try data(of: file) else { return "\(name) is not there yet." }
        guard let settings = Self.settings(in: data) else {
            let line = Self.brokenLine(in: data).map { " near line \($0)" } ?? ""
            return "\(name) has a mistake\(line). Often a comma is missing or there is one too many."
        }
        // A service reads only one of them, so the other hooks would be lost.
        if let key = Self.doubleKey(in: settings) ?? settings[plan.root].flatMap(Self.doubleKey) {
            return "\(name) has “\(key)” twice in the same place. Put both into one."
        }
        let line = settings["statusLine"]?["command"]?.text ?? ""
        let isDone = !plan.usesStatusLine
            || StatusLine.isDone(line, own: own, ours: command) && StatusLine.isReadable(settings)
        if plan.isComplete(in: settings, command: command), isDone { return nil }
        if hasOldLines(settings) {
            return "\(name) has lines that differ from the ones here. Take them out, and then copy them again."
        }
        let missing = missingEvents(in: settings)
        guard missing.isEmpty else { return "\(name) has no line yet for \(missing.formatted())." }
        return hasNoEnd(settings)
            ? "In \(name), the text for the end of the status line is missing."
            : "In \(name), the status line is not right yet. Each of our texts has to be there once and as it is, "
                + "one right before your own command and one right behind it. If you changed your own command since "
                + "the steps were made, close this window and open it again."
    }

    private func hasNoEnd(_ settings: JSONText) -> Bool {
        settings["statusLine"]?["command"]?.text.flatMap(StatusLine.withoutEnd) != nil
    }

    private static func doubleKey(in settings: JSONText) -> String? {
        guard case .object(let members) = settings else { return nil }
        var seen = Set<String>()
        return members.compactMap { JSONText.scalar($0.key).text }.first { !seen.insert($0).inserted }
    }

    /// About where the JSON ends to make sense. Nil if the Mac does not tell.
    static func brokenLine(in data: Data) -> Int? {
        do {
            _ = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
            return nil
        } catch {
            guard let index = (error as NSError).userInfo["NSJSONSerializationErrorIndex"] as? Int else { return nil }
            return data.prefix(index).count { $0 == 0x0A } + 1
        }
    }

    private func missingEvents(in settings: JSONText) -> [String] {
        plan.events.filter { event in
            let ours = plan.entry(event, command: command)
            return settings[plan.root]?[event]?.items?.contains { $0.meansTheSame(as: ours) } != true
        }
    }

    /// Ours, but not as we would add them now.
    private func hasOldLines(_ settings: JSONText) -> Bool {
        let missing = missingEvents(in: settings)
        return plan.eventsWithOurs(in: settings).contains { !plan.events.contains($0) || missing.contains($0) }
    }

    private static func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }
}
