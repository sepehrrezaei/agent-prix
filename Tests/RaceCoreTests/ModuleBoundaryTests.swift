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

        let forbidden = /^\s*(@\w+(\([^)]*\))?\s+)*((public|package|internal|private|fileprivate)\s+)?import\s+((struct|class|enum|protocol|func|var|let|typealias)\s+)?(SwiftUI|AppKit|Cocoa|RaceScreens)\b/
            .anchorsMatchLineEndings()
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            #expect(source.firstMatch(of: forbidden) == nil, "\(file.lastPathComponent) imports screen code")
        }
    }
}
