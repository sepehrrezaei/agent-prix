import Foundation

/// The race as plain text, for the status command.
public struct StatusReport: Sendable {
    public var rules: FuelRules
    public var time = TimeText()

    public init(rules: FuelRules = FuelRules()) {
        self.rules = rules
    }

    public func text(for race: RaceSnapshot, at now: Date) -> String {
        var lines = ["AGENTS"]
        lines += race.agents.isEmpty ? ["  None"] : race.agents.flatMap { self.lines(for: $0, at: now) }
        lines += ["", "LIMITS"]
        lines += race.tanks.isEmpty ? ["  None"] : race.tanks.flatMap { self.lines(for: $0, at: now) }
        return lines.joined(separator: "\n")
    }

    private func lines(for agent: Agent, at now: Date) -> [String] {
        var title = agent.projectFolder?.inOneLine ?? "Folder not known"
        if let name = agent.sessionName { title += " · \(name.inOneLine)" }
        if agent.numberInFolder > 1 { title += " #\(agent.numberInFolder)" }
        var facts = [
            agent.service.displayName.inOneLine,
            "\(agent.state.words) for \(TimeText.duration(now.timeIntervalSince(agent.stateSince)))",
            "worked today \(TimeText.duration(agent.workedToday.total(at: now)))",
        ]
        if let helpers = agent.helperCount { facts.append("helpers \(helpers)") }
        if let app = agent.hostApp { facts.append(app.name.inOneLine) }
        return ["  \(title)", "    " + facts.joined(separator: ", ")]
    }

    private func lines(for tank: Tank, at now: Date) -> [String] {
        var title = tank.account.service.displayName.inOneLine
        if let name = tank.accountName { title += " · \(name.inOneLine)" }
        if let updatedAt = tank.updatedAt {
            title += ", updated \(TimeText.duration(now.timeIntervalSince(updatedAt))) ago"
        }
        var lines = ["  \(title)"]
        switch tank.fuel {
        case .unknown: lines.append("    Unknown")
        case .payPerUse: lines.append("    Pay per use")
        case .noLimit: lines.append("    No limit")
        case .limits(let limits): lines += limits.map { "    " + line(for: $0, at: now) }
        }
        switch tank.extraCredits {
        case .unlimited: lines.append("    Extra credits: unlimited")
        case .amount(let amount, let unit): lines.append("    Extra credits: \(amount)\(unit.map { " \($0.inOneLine)" } ?? "")")
        case nil: break
        }
        return lines
    }

    private func line(for limit: Limit, at now: Date) -> String {
        let reading = rules.reading(of: limit, at: now)
        let left = switch reading.level {
        case .unknown: "Unknown"
        case .left(let fuel): fuel.isEmpty ? "Empty" : "\(fuel.percent)% left"
        }
        var line = "\(limit.group.map { "\($0.inOneLine), " } ?? "")\(limit.name.inOneLine): \(left)"
        if reading.status == .low { line += " (low)" }
        if let refuelsAt = reading.refuelsAt { line += ", refuels \(time.moment(refuelsAt, now: now))" }
        return line
    }
}

extension String {
    /// A name can hold a line break, or a command that Terminal would follow.
    fileprivate var inOneLine: String {
        var text = String.UnicodeScalarView()
        for scalar in unicodeScalars {
            switch scalar.properties.generalCategory {
            // Format characters can turn the direction of the text around. The
            // one that joins emoji and letters is harmless.
            case .control, .lineSeparator, .paragraphSeparator: text.append("\u{FFFD}")
            case .format where scalar != "\u{200D}" && scalar != "\u{200C}": text.append("\u{FFFD}")
            default: text.append(scalar)
            }
        }
        return String(text)
    }
}

extension AgentState {
    /// The words people see, the same in every look.
    public var words: String {
        switch self {
        case .working: "Working"
        case .needsYou: "Your turn"
        case .finished: "Finished"
        case .parked: "Parked"
        case .outOfFuel: "Out of fuel"
        case .noSignal: "No signal"
        case .loaded: "Loaded"
        }
    }
}
