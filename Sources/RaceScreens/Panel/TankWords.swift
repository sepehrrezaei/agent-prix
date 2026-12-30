import Foundation
import RaceCore

/// Every word in the fuel rows, for the eye and for VoiceOver.
struct TankWords {
    var time = TimeText()
    var now: Date

    let otherLimits = "Other limits"
    let unknown = "Unknown"
    /// For an agent that is connected.
    let notKnownYet = "Limits not known yet"
    let payPerUse = "Pay per use"
    let noLimit = "No limit"

    /// A local model server goes by its own name.
    func name(_ tank: Tank) -> String {
        if tank.account.service == .localModel, let name = tank.accountName { return name }
        return tank.account.service.displayName
    }

    /// Tells two accounts of one service apart.
    func accountName(_ tank: Tank) -> String? {
        tank.account.service == .localModel ? nil : tank.accountName
    }

    func state(_ state: ConnectedState?) -> String? {
        switch state {
        case .ready: "Ready"
        case .stepLeft: "One step left"
        // Its car says the rest.
        case .racing, nil: nil
        }
    }

    func credits(_ tank: Tank) -> String? {
        switch tank.extraCredits {
        case .unlimited: "Unlimited extra credits"
        case .amount(let amount, let unit): "+ \(amount.formatted()) \(unit ?? "credits")"
        case nil: nil
        }
    }

    func amount(_ reading: LimitReading) -> String {
        switch reading.level {
        case .unknown: unknown
        case .left(let fuel): fuel.isEmpty ? "Empty" : "\(fuel.percent)%"
        }
    }

    /// Only when fuel is low or empty, and the service gave a time.
    func refuel(_ reading: LimitReading) -> String? {
        guard reading.status == .low || reading.status == .empty else { return nil }
        return refuelTime(reading).map { "till \($0)" }
    }

    func refuelTime(_ reading: LimitReading) -> String? {
        reading.refuelsAt.map { time.moment($0, now: now) }
    }

    // MARK: Details

    /// Such as "Gemini, weekly".
    func name(_ limit: Limit) -> String {
        guard let group = limit.group else { return limit.name }
        // A group can carry the name already, such as "Spending".
        if group.localizedCaseInsensitiveContains(limit.name) { return group }
        return "\(group), \(limit.name == "Weekly" ? "weekly" : limit.name)"
    }

    /// Where no table says that it is a limit.
    func longName(_ limit: Limit) -> String {
        limit.group == nil && [.fiveHour, .weekly].contains(limit.window) ? "\(limit.name) limit" : name(limit)
    }

    /// Such as "62% left".
    func amountLeft(_ reading: LimitReading) -> String {
        if case .left(let fuel) = reading.level, !fuel.isEmpty { return "\(amount(reading)) left" }
        return amount(reading)
    }

    /// One limit in one sentence.
    func limit(_ limit: Limit, _ reading: LimitReading) -> String {
        ["\(name(limit)), \(amountLeft(reading))", refuelTime(reading).map { "refuels \($0)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// Why there is no list of limits.
    func withoutLimits(_ tank: Tank, _ state: ConnectedState? = nil) -> String {
        switch tank.fuel {
        case .unknown, .limits: "\(name(tank)) has not reported its limits yet. " + waysToGetLimits(tank, state)
        case .payPerUse: "This account has no limits. You pay for what you use."
        case .noLimit: "This model runs on your Mac, so it has no limit."
        }
    }

    /// What the user can do about it.
    private func waysToGetLimits(_ tank: Tank, _ state: ConnectedState?) -> String {
        switch tank.account.service {
        case .claudeCode:
            switch state {
            case nil: "Once it is connected, it does so with its next answer in the terminal."
            // Without hooks it has no status line either.
            case .stepLeft: "It can do so after that step."
            case .ready, .racing: "It does so with its next answer in the terminal."
            }
        case .codex: askingCommand("codex")
        case .antigravity: askingCommand("agy")
        default: ""
        }
    }

    private func askingCommand(_ command: String) -> String {
        "We ask its command “\(command)” every five minutes. Check that this command is installed and up to date, "
            + "and that you are signed in."
    }

    func updated(_ tank: Tank) -> String? {
        tank.updatedAt.map { date in
            let age = now.timeIntervalSince(date)
            return age < 60 ? "Updated just now" : "Updated \(TimeText.duration(age)) ago"
        }
    }

    /// The whole row in one sentence.
    func row(_ tank: Tank, _ reading: TankReading, _ state: ConnectedState? = nil) -> String {
        var parts = [name(tank), accountName(tank), self.state(state)]
        switch reading {
        case .unknown: parts.append(state == nil ? "fuel unknown" : notKnownYet)
        case .payPerUse: parts.append(payPerUse)
        case .noLimit: parts.append(noLimit)
        case .otherLimits(let limit): parts.append("\(otherLimits), \(spoken(limit))")
        case .limits(let fiveHour, let weekly):
            parts += [("5-hour limit", fiveHour), ("weekly limit", weekly)].map { name, reading in
                reading.map { "\(name) \(spoken($0))" }
            }
        }
        parts.append(credits(tank))
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    private func spoken(_ reading: LimitReading) -> String {
        var words = switch reading.status {
        case .unknown: "unknown"
        case .empty: "empty"
        case .low: "low, \(amount(reading)) left"
        case .fine: "\(amount(reading)) left"
        }
        if refuel(reading) != nil, let time = refuelTime(reading) { words += ", refuels \(time)" }
        return words
    }
}
