import Foundation
import RaceCore

/// What a notification says. It names the project folder and the app. Never the
/// session name, because a service may make that from the conversation.
struct AlertWords: Equatable {
    var title: String
    var text: String

    init(_ alert: RaceAlert, now: Date, time: TimeText = TimeText()) {
        let words = TankWords(time: time, now: now)
        switch alert {
        case .waiting(let agent):
            title = Self.title(agent, "your turn")
            text = "\(agent.service.displayName) is waiting\(Self.place(agent))"
        case .finished(let agent):
            title = Self.title(agent, "finished")
            text = "\(agent.service.displayName) is done\(Self.place(agent))"
        case .low(let tank, let limit):
            title = "\(Self.name(tank, words)) fuel is low"
            let amount = words.amount(LimitReading(level: limit.level, status: .low))
            text = "\(words.name(limit)) limit: \(amount) left" + Self.refuel(limit, words)
        case .empty(let tank, let limit):
            title = "\(Self.name(tank, words)) tank is empty"
            text = "\(words.name(limit)) limit: nothing left" + Self.refuel(limit, words)
        case .refuelled(let tank, let limit):
            title = "\(Self.name(tank, words)) is refuelled"
            text = "\(words.name(limit)) limit has reset"
        }
    }

    private static func title(_ agent: Agent, _ news: String) -> String {
        guard let folder = agent.projectFolder.map({ ($0 as NSString).lastPathComponent }) else {
            return "\(agent.service.displayName): \(news)"
        }
        // The same number as in the lane, for two agents in one folder.
        let number = agent.numberInFolder > 1 ? " #\(agent.numberInFolder)" : ""
        return "\(folder)\(number): \(news)"
    }

    private static func place(_ agent: Agent) -> String {
        agent.hostApp.map { " in \($0.name)" } ?? ""
    }

    private static func name(_ tank: Tank, _ words: TankWords) -> String {
        words.name(tank) + (words.accountName(tank).map { " (\($0))" } ?? "")
    }

    private static func refuel(_ limit: Limit, _ words: TankWords) -> String {
        limit.refuelsAt.map { ". Refuels \(words.time.moment($0, now: words.now))" } ?? ""
    }
}
