import SwiftUI

// The parts that all pages of Settings share.

struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.look) private var look

    var body: some View {
        VStack(spacing: 0) { content }
            .background(look.palette.card, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(look.palette.line) }
    }
}

struct SettingsRow<Control: View>: View {
    private let title: String
    private let note: String?
    private let control: Control
    @Environment(\.look) private var look

    init(_ title: String, note: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.note = note
        self.control = control()
    }

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(look.type.strong)
                if let note { SettingsNote(note) }
            }
            Spacer(minLength: 0)
            control
        }
        .modifier(SettingsRowFrame())
    }
}

struct SettingsRowFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
    }
}

struct SettingsNote: View {
    private let text: String
    @Environment(\.look) private var look

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(look.type.small)
            .foregroundStyle(look.palette.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsLine: View {
    @Environment(\.look) private var look

    var body: some View { Rectangle().fill(look.palette.line).frame(height: 1) }
}

struct SettingsSwitch: View {
    private let title: String
    @Binding private var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(title, isOn: $isOn).toggleStyle(.switch).labelsHidden()
    }
}
