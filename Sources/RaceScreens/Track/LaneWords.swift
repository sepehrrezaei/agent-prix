import Foundation
import RaceCore

/// What a lane says.
struct LaneWords: Equatable {
    var project: String
    /// Tells two agents of one service in one folder apart.
    var detail: String?
    var service: String
    /// Beside the car. Nil while it simply works.
    var label: String?
    /// The same when nothing moves, so that a working car says so.
    var stillLabel: String
    var spoken: String

    init(_ agent: Agent, among agents: [Agent]) {
        let folder = agent.projectFolder.map { ($0 as NSString).lastPathComponent }
        project = folder ?? agent.sessionName ?? "No folder"
        service = agent.service.displayName

        let sharing = agents.filter { $0.service == agent.service && $0.projectFolder == agent.projectFolder }
        if folder != nil, sharing.count > 1 {
            let sameName = sharing.filter { $0.sessionName == agent.sessionName }.count > 1
            let number = agent.numberInFolder > 1 ? "#\(agent.numberInFolder)" : nil
            detail = agent.sessionName.map { sameName ? [$0, number].compactMap(\.self).joined(separator: " ") : $0 }
                ?? number
        }

        let helpers = agent.helperCount.flatMap { count in
            count > 0 ? (count == 1 ? "1 helper" : "\(count) helpers") : nil
        }
        label = agent.state == .working ? helpers : agent.state.words
        stillLabel = agent.state == .working ? ([agent.state.words, helpers].compactMap(\.self).joined(separator: ", ")) : agent.state.words
        spoken = [project, detail, service, agent.state.words, agent.state == .working ? helpers : nil]
            .compactMap(\.self).joined(separator: ", ")
    }
}
