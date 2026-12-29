import RaceCore
import SwiftUI

/// What the details are open for. One value, so only one can be open at a time.
enum OpenDetails: Hashable {
    case agent(AgentID)
    case tank(AccountID)
}

extension Binding<OpenDetails?> {
    /// A second click closes the same details.
    func toggle(_ details: OpenDetails) {
        wrappedValue = wrappedValue == details ? nil : details
    }
}

/// A lane or a tank that opens its details below itself.
struct OpensDetails<Label: View>: View {
    var details: OpenDetails
    @Binding var opened: OpenDetails?
    @ViewBuilder var label: Label

    var body: some View {
        Button { $opened.toggle(details) } label: { label.contentShape(.rect) }
            .buttonStyle(.plain)
            .panelItem(.details(details)) { $opened.toggle(details) }
            .accessibilityValue(opened == details ? "Details open" : "Details closed")
    }
}
