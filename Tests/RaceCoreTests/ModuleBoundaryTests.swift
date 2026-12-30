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

        let sources = try files.map { try String(contentsOf: $0, encoding: .utf8) }
        let found = try screenImports(in: sources.joined(separator: "\n"))
        #expect(found.isEmpty, "\(module) imports \(found.sorted())")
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
        #expect(try screenImports(in: source) == ["AppKit", "SwiftUI"])
    }

    /// Let the Swift parser distinguish imports from comments and strings.
    /// Include every conditional branch, even on a different build host.
    private func screenImports(in source: String) throws -> Set<String> {
        let input = source.replacing(/^\h*#(if|elseif|else|endif)\b.*/.anchorsMatchLineEndings(), with: "")
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).swift")
        defer { try? FileManager.default.removeItem(at: file) }
        try input.write(to: file, atomically: true, encoding: .utf8)
        let compiler = Process(), output = Pipe()
        compiler.executableURL = URL(filePath: "/usr/bin/swiftc")
        compiler.arguments = ["-frontend", "-swift-version", "6", "-emit-imported-modules", file.path(percentEncoded: false)]
        compiler.standardOutput = output
        try compiler.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        compiler.waitUntilExit()
        try #require(compiler.terminationStatus == 0)
        let modules = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init)
        return Set(modules).intersection(["SwiftUI", "AppKit", "Cocoa", "RaceScreens"])
    }
}
