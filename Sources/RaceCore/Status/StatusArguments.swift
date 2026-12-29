/// What the words after the status command ask for.
public enum StatusArguments: Hashable, Sendable {
    case report(watches: Bool)
    case demo(DemoSituation)
    case help
    /// Nothing is guessed: a wrong name could pass for the right one.
    case notUnderstood

    /// `words` without the name of the command itself.
    public init(_ words: [String]) {
        switch words {
        case []: self = .report(watches: false)
        case ["--watch"]: self = .report(watches: true)
        case ["--help"], ["-h"]: self = .help
        case ["--demo"]: self = .demo(.race)
        default:
            // A demo does not change, so there is nothing to watch.
            if words.count == 2, words[0] == "--demo", let situation = DemoSituation(rawValue: words[1]) {
                self = .demo(situation)
            } else {
                self = .notUnderstood
            }
        }
    }
}
