import Foundation
import Testing

/// Keeps docs/test-coverage.md true: it may name only tests that exist.
@Suite struct CoverageListTests {
    private let root = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func namesEveryRequirementAndOnlyRealTests() throws {
        let list = try String(contentsOf: root.appending(path: "docs/test-coverage.md"), encoding: .utf8)
        for number in 1...39 { #expect(list.contains("| R\(number) |"), "R\(number) is missing") }

        let files = try #require(FileManager.default.enumerator(
            at: root.appending(path: "Tests"), includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let tests = try files.reduce(into: Set<String>()) {
            $0.formUnion(Self.tests(in: try String(contentsOf: $1, encoding: .utf8)))
        }
        let names = Self.names(in: list)
        #expect(names.count > 60)
        for name in names { #expect(tests.contains(name), "\(name) is not a test") }
    }

    @Test func aHelperOrAMissingNameIsNotATest() {
        let list = """
            Text with `aWordInCode`.
            | R1 | `lowStartsBelow25Percent`, `missing_2` | |
            | R2 | `settle` | `someone` has to look |
            """
        // Not one text, or the lines would count as tests of this file.
        let code = [
            "    @Test func lowStartsBelow25Percent() {", "    }",
            "    @Test(arguments: [", "        1, 2,", "    ])", "    func hasArguments(number: Int) {", "    }",
            "    private func settle() {", "    // @Test func missing_2() {",
        ].joined(separator: "\n")
        #expect(Self.names(in: list) == ["lowStartsBelow25Percent", "missing_2", "settle", "someone"])
        #expect(Self.tests(in: code) == ["lowStartsBelow25Percent", "hasArguments"])
    }

    /// Everything written as code in the tables, whatever letters it has.
    private static func names(in list: String) -> [String] {
        list.split(separator: "\n").filter { $0.hasPrefix("|") }.flatMap { row in
            row.split(separator: "`", omittingEmptySubsequences: false).enumerated()
                .filter { $0.offset % 2 == 1 }.map { String($0.element) }
        }
    }

    /// The first function after each `@Test`. Other functions are only helpers.
    private static func tests(in code: String) -> Set<String> {
        var names = Set<String>()
        var isMarked = false
        for line in code.split(separator: "\n") {
            if line.drop(while: { $0 == " " }).hasPrefix("@Test") { isMarked = true }
            guard isMarked, let match = line.firstMatch(of: /\bfunc (\w+)/) else { continue }
            names.insert(String(match.1))
            isMarked = false
        }
        return names
    }
}
