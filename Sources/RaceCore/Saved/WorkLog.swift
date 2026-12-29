import Foundation

/// Time worked today, so that a restart of the app does not lose it. It holds
/// only which agent it was: no folder, name or text. A local model goes by the
/// name of the model.
public struct WorkLog: Hashable, Sendable, Codable {
    public struct Entry: Hashable, Sendable, Codable {
        public var agent: AgentID
        public var seconds: TimeInterval
        /// `seconds` holds all work before this moment. News from before it can
        /// arrive again after a restart, and must not count twice.
        public var countedUntil: Date

        public init(agent: AgentID, seconds: TimeInterval, countedUntil: Date) {
            self.agent = agent
            self.seconds = seconds
            self.countedUntil = countedUntil
        }

        /// The first version of this file had no `countedUntil`. All work until
        /// now then counts as held already, so none of it is lost or counted twice.
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            agent = try container.decode(AgentID.self, forKey: .agent)
            seconds = try container.decode(TimeInterval.self, forKey: .seconds)
            countedUntil = try container.decodeIfPresent(Date.self, forKey: .countedUntil) ?? Date()
        }
    }

    /// The day as people write it, such as "2026-12-26".
    public var day: String
    public var entries: [Entry]

    public init(day: String, entries: [Entry]) {
        self.day = day
        self.entries = entries
    }

    static func day(of date: Date, in calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
