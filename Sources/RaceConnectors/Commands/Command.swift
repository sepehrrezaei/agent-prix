import Foundation
import os

/// Runs a service's own command, for a limited time. The app never waits for
/// it on its main thread, and nothing stays behind.
struct Command: Sendable {
    var executable: String
    var arguments: [String]
    var environment: [String: String]
    var folder: URL
    var timeLimit: Duration

    private static let maximumOutput = 1_048_576

    /// What to do after a line of output.
    enum Step<Answer: Sendable>: Sendable {
        case wait
        case send(String)
        case finish(Answer)
    }

    /// Everything the command printed. Nil if it failed or took too long.
    func output() async -> Data? {
        await run(takesInput: false) { child, shouldGiveUp in
            var output = Data()
            while let part = child.read(shouldGiveUp: shouldGiveUp) {
                if part.isEmpty { return child.stop() == 0 ? output : nil }
                output += part
                if output.count > Self.maximumOutput { break }
            }
            _ = child.stop()
            return nil
        }
    }

    /// Talks with a command that reads and writes lines. Nil if it ends, or
    /// time runs out, before `onLine` finishes.
    func talk<Answer: Sendable>(
        first: String, onLine: @escaping @Sendable (Data) -> Step<Answer>
    ) async -> Answer? {
        await run(takesInput: true) { child, shouldGiveUp in
            defer { _ = child.stop() }
            child.write(Data((first + "\n").utf8))
            var rest = Data()
            while let part = child.read(shouldGiveUp: shouldGiveUp), !part.isEmpty {
                rest += part
                while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                    let line = Data(rest[..<end])
                    rest = Data(rest[(end + 1)...])
                    switch onLine(line) {
                    case .wait: break
                    case .send(let text): child.write(Data((text + "\n").utf8))
                    case .finish(let answer): return answer
                    }
                }
                if rest.count > Self.maximumOutput { return nil }
            }
            return nil
        }
    }

    private func run<Answer: Sendable>(
        takesInput: Bool, _ work: @escaping @Sendable (ChildProcess, () -> Bool) -> Answer?
    ) async -> Answer? {
        let isCancelled = OSAllocatedUnfairLock(initialState: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let end = ContinuousClock.now + timeLimit
                    let shouldGiveUp = { isCancelled.withLock { $0 } || ContinuousClock.now >= end }
                    guard !shouldGiveUp(), let child = ChildProcess(
                        executable: executable, arguments: arguments, environment: environment,
                        folder: folder.path(percentEncoded: false), takesInput: takesInput)
                    else {
                        continuation.resume(returning: nil)
                        return
                    }
                    continuation.resume(returning: work(child, shouldGiveUp))
                }
            }
        } onCancel: {
            isCancelled.withLock { $0 = true }
        }
    }
}
