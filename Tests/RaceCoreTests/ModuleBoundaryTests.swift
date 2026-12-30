import Foundation
import Testing

/// The core has to be usable without a window, so it must not import screen code.
@Suite struct ModuleBoundaryTests {
    @Test(arguments: ["RaceCore", "RaceConnectors", "RaceHelper", "RaceStatus"])
    func importsNoScreenCode(module: String) throws {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let folder = root.appending(path: "Sources/\(module)")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)

        let sources = try files.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
        let problems = try diagnostics(sources)
        #expect(problems.isEmpty, "\(module): \(problems.joined(separator: "\n"))")
    }

    /// Keep a single compiler invocation on the passing path.
    private func diagnostics(_ sources: [(String, String)]) throws -> [String] {
        let combined = try parse(sources.map { $0.1 }.joined(separator: "\n"))
        guard !combined.isEmpty else { return [] }
        var problems: [String] = []
        for (name, source) in sources {
            let problem = try parse(source)
            if !problem.isEmpty { problems.append("\(name): \(problem)") }
        }
        return problems.isEmpty ? [combined] : problems
    }

    @Test func diagnosticsIdentifyTheSourceFile() throws {
        let messages = try diagnostics([("Good.swift", "import Foundation"), ("Bad.swift", "import AppKit")])
        #expect(messages.count == 1 && messages.first?.contains("Bad.swift: AppKit") == true)
        let broken = try diagnostics([("Broken.swift", "import ;")])
        #expect(broken.first?.contains("Broken.swift:") == true)
    }

    @Test func parsesImportsAcrossStatementsAndComments() throws {
        let source = """
        import Foundation; import AppKit
        /* Outer /* nested */
        import Cocoa
        */
        let text = "import RaceScreens"
        #if false
        import struct SwiftUI.View
        #endif
        """
        #expect(try parse(source) == "AppKit, SwiftUI")
    }

    /// Let the Swift parser distinguish imports from comments and strings.
    /// Include every conditional branch, even on a different build host.
    private func parse(_ source: String) throws -> String {
        let input = source.replacing(/^\h*#(if|elseif|else|endif)\b.*/.anchorsMatchLineEndings(), with: "")
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).swift")
        defer { try? FileManager.default.removeItem(at: file) }
        try input.write(to: file, atomically: true, encoding: .utf8)
        let compiler = Process(), output = Pipe()
        compiler.executableURL = URL(filePath: "/usr/bin/swiftc")
        compiler.arguments = ["-frontend", "-swift-version", "6", "-emit-imported-modules", file.path(percentEncoded: false)]
        compiler.standardOutput = output
        compiler.standardError = output
        try compiler.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        compiler.waitUntilExit()
        if compiler.terminationStatus != 0 {
            return String(decoding: data, as: UTF8.self).replacingOccurrences(
                of: file.path(percentEncoded: false), with: "source")
        }
        let modules = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        return Set(modules).intersection(["SwiftUI", "AppKit", "Cocoa", "RaceScreens"]).sorted().joined(separator: ", ")
    }
}
