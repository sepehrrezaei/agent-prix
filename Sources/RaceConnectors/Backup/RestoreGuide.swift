import Foundation
import RaceCore

/// Where each file lies in a backup, and the "Read me" that says how to put it
/// back by hand. It is for someone who has never opened a hidden folder.
struct RestoreGuide {
    struct Place {
        /// The agent, with a number if it has settings in more than one folder.
        var folder: String
        /// The real file, so also behind a link: replacing the link would cut it off.
        var file: URL
        /// The place that the agent knows.
        var original: URL
        var service: ServiceID
        /// Nil if there was no file.
        var data: Data?

        var name: String { file.lastPathComponent }
        /// The real name, so that nobody has to rename anything. Only a dot at the
        /// start is left out, because Finder would hide the file.
        var nameInBackup: String { Self.withoutDot(name) }
        var pathInBackup: String { "\(folder)/\(nameInBackup)" }
        /// For today's file. In the same place, because the Desktop can be in iCloud.
        var folderForToday: String { "Before restoring \((nameInBackup as NSString).deletingPathExtension)" }
        /// Our lines are never in the other settings of Codex.
        var canHoldHooks: Bool { service != .codex || file.pathExtension != "toml" }

        static func withoutDot(_ name: String) -> String {
            let rest = name.drop { $0 == "." }
            return rest.isEmpty ? name : String(rest)
        }
    }

    static let name = "Read me.txt"

    let places: [Place]
    private let kind: BackupKind
    private let date: String

    init(_ items: [BackupItem], kind: BackupKind, now: Date = .now) {
        places = Self.places(of: items)
        self.kind = kind
        date = now.formatted(date: .long, time: .shortened)
    }

    /// Everything in the backup, by its path there.
    var contents: [String: Data] {
        var contents = [Self.name: Data(text.utf8)]
        for place in places { contents[place.pathInBackup] = place.data }
        return contents
    }

    private static func places(of items: [BackupItem]) -> [Place] {
        var folders: [(service: ServiceID, parent: URL, name: String, files: Set<String>)] = []
        return items.map { item in
            let file = HookSetup.target(of: item.file), parent = item.file.deletingLastPathComponent()
            // Disk images do not tell "A" from "a".
            let key = Place.withoutDot(file.lastPathComponent).lowercased()
            let known = folders.firstIndex {
                $0.service == item.service && $0.parent == parent && !$0.files.contains(key)
            }
            let index = known ?? folders.count
            if known == nil {
                let number = folders.count(where: { $0.service == item.service }) + 1
                let name = item.service.displayName + (number == 1 ? "" : " \(number)")
                folders.append((item.service, parent, name, []))
            }
            folders[index].files.insert(key)
            return Place(
                folder: folders[index].name, file: file, original: item.file, service: item.service, data: item.data)
        }
    }

    // MARK: The words

    var text: String {
        ([start] + places.map(steps) + [end]).joined(separator: "\n\n\n") + "\n"
    }

    private var start: String {
        let app = AppIdentity.displayName
        let what = switch kind {
        case .beforeChange:
            "This backup has your settings files as they were on \(date), just before \(app) changed them."
        case .oldCopies:
            "This backup has copies of your settings files. An older version of \(app) made them before it changed "
                + "the files. The backup itself is from \(date)."
        }
        return """
            HOW TO RESTORE YOUR SETTINGS

            \(what)


            DO YOU NEED IT?

            To take out only what \(app) added, you don’t need this backup. Open \(app), then Settings, then Teams, \
            and choose “Remove connections”. Your own settings stay as they are.

            Use the backup if that fails, or if a settings file is damaged. Restore only the file with the problem.

            The easy way is “Restore from backup”, on the same page of \(app). It asks for this file and its password. \
            The steps below are for doing it by hand.


            WHAT YOU LOSE

            The whole file goes back to how it was then. Everything that you or the agent changed in it later is \
            gone. That is why the steps keep today’s file too, in a new folder.
            """
    }

    private func steps(for place: Place) -> String {
        let name = place.name, copy = place.nameInBackup, app = AppIdentity.displayName
        let folder = (place.file.pathForPeople as NSString).deletingLastPathComponent
        var steps = [
            place.service.wordsToQuit,
            // At the start of its line, so that no spaces are copied with it.
            "Copy this line: select it, and press Command-C.\n\n\(folder)\n",
            "Click Finder in the Dock, and press Command-N. A new window opens.",
            "Press Command-Shift-G, then Command-V, and then Return. The window now shows that folder.",
        ]
        if name != copy {
            steps.append("If you don’t see \(name), press Command-Shift-Period. Finder hides names that "
                + "start with a dot.")
        }
        steps.append("Press Command-Shift-N to make a folder, type “\(place.folderForToday)”, and press Return. If "
            + "that name is taken, add a number to it.")
        let toKeep = steps.count + 1
        steps.append("In the same window, drag \(name) into the new folder. That keeps today’s file. If there is no "
            + "\(name), go on with the next step.")
        var intro = ""
        if place.data == nil {
            intro = "This file did not exist yet, so it is not in the backup. If there is one now, these steps take it "
                + "out of use.\n\n"
        } else {
            steps.append("Press Command-N for a second window. In its sidebar, click “\(app) backup”, and open "
                + "the folder “\(place.folder)”. Put the two windows side by side.")
            steps.append("Drag \(copy) from the second window into the first one, next to the new folder and not into "
                + "it. If Finder asks whether to replace a file, click Stop, and do step \(toKeep) first.")
            if name != copy {
                steps.append("In the first window, click \(copy) and press Return. Press Command-Left Arrow to go to "
                    + "the start of the name, type a dot, and press Return. It is now called \(name). If Finder "
                    + "warns you about the dot, choose to use it.")
            }
        }
        steps.append("Start \(place.service.displayName) again.")
        let list = steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return "\(place.folder.uppercased()): \(name)\n\n\(intro)\(list)"
    }

    private var end: String {
        let app = AppIdentity.displayName
        var signs = ["The agent starts and does not complain about its settings."]
        let names = Set(places.filter(\.canHoldHooks).map(\.name)).sorted()
        if !names.isEmpty {
            signs.append("If your \(names.joined(separator: " or ")) is now as it was before you connected the agent, "
                + "\(app) no longer shows that agent as connected. You can connect it again.")
        }
        if places.contains(where: { $0.service == .codex }) {
            signs.append("Codex may ask about its hooks again. Approve only the ones you know.")
        }
        return """
            DID IT WORK?

            \(signs.map { "- \($0)" }.joined(separator: "\n"))

            If it did not work, go back to today’s file:
            1. Quit the agent again, as in its step 1.
            2. If you put a file from the backup there, delete that file.
            3. Drag today’s file out of the folder that you made in this restore, back to where it was.


            AT THE END

            1. When all works, and you need nothing from today’s files any more, drag each folder “Before \
            restoring …” that you made to the Trash. Do the same with other copies that you took out of this backup. \
            They can hold keys, and they have no password. Then click the Trash in the Dock. Hold Control, click \
            each of these items, and choose Delete Immediately. Everything else in the Trash stays.
            2. In the sidebar of a Finder window, click the eject button next to “\(app) backup”. The backup stays \
            where you saved it, and still needs its password.
            """
    }
}
