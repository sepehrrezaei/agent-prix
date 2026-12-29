import Foundation
import RaceCore
import SwiftUI

/// What is known about one agent, as names and values. A fact that nobody
/// reported is left out. It has no place for the text of a conversation.
struct CarFacts: Equatable {
    struct Fact: Equatable {
        var name: String
        var value: String
    }

    var facts: [Fact] = []

    /// The lane above already says the service.
    init(_ agent: Agent, now: Date) {
        func add(_ name: String, _ value: String?) {
            if let value { facts.append(Fact(name: name, value: value)) }
        }
        add("App", agent.hostApp?.name)
        add("Session", agent.sessionName)
        add("Folder", agent.projectFolder.map { ($0 as NSString).abbreviatingWithTildeInPath })
        add("Helpers", agent.helperCount.map(String.init))
        if agent.state == .needsYou {
            add("Waiting", TimeText.duration(now.timeIntervalSince(agent.stateSince)))
        }
        if agent.state == .working {
            add("Working now", TimeText.duration(agent.workedToday.current(at: now)))
        }
        // A model that cannot say when it is busy has no time worked.
        let total = agent.workedToday.total(at: now)
        if total > 0 { add("Worked today", TimeText.duration(total)) }
    }
}

struct CarDetails: View {
    var agent: Agent
    var now: Date
    var openApp: (HostApp) -> Void
    @Environment(\.look) private var look

    /// Not for an app that is gone, or a made-up one that this Mac never had.
    static func canOpenApp(of agent: Agent) -> Bool { agent.hostApp?.location != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(CarFacts(agent, now: now).facts, id: \.name) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(fact.name).foregroundStyle(look.palette.secondaryText).fixedSize()
                    Spacer(minLength: 0)
                    // The start and the end of a folder say the most.
                    Text(fact.value).lineLimit(1).truncationMode(.middle).help(fact.value)
                }
                .accessibilityElement(children: .combine)
            }
            if let app = agent.hostApp, Self.canOpenApp(of: agent) {
                Button("Open \(app.name)") { openApp(app) }
                    .buttonStyle(SetupButtonStyle(isMain: true, isSmall: true))
                    .panelItem(.openApp, cornerRadius: 8) { openApp(app) }
                    .padding(.top, 7)
            }
        }
        .font(look.type.body)
        .foregroundStyle(look.palette.text)
        .padding(.init(top: look.scenery == nil ? 4 : 12, leading: look.sizes.cardPadding, bottom: 14, trailing: look.sizes.cardPadding))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(look.palette.carDetails)
    }
}
