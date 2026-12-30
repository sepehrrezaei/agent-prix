import AppKit
import RaceCore
import SwiftUI

/// Shows someone how to add our lines themselves, and checks the result.
struct ByHandPage: View {
    var model: SetupModel
    @State private var chosen: ServiceID?
    @Environment(\.look) private var look

    private var rows: [SetupModel.Row] { model.rows.filter { model.byHand.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add the lines yourself").font(look.type.title)
                .accessibilityAddTraits(.isHeader)
            Text("The app then only reads your settings files. Make a copy of each file first. To take the lines out "
                + "again, delete them, or choose “Remove connections” in Settings under Teams.")
                .foregroundStyle(look.palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            if let row = rows.first(where: { $0.id == chosen }) ?? rows.first {
                if rows.count > 1 {
                    Picker("Agent", selection: Binding { row.id } set: { chosen = $0 }) {
                        ForEach(rows) { Text($0.setup.service.displayName).tag($0.id) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                } else {
                    Text(row.setup.service.displayName).font(look.type.strong)
                }
                ServiceByHand(row: row, guide: model.handGuides[row.id], problems: model.handProblems[row.id]) {
                    await model.checkByHand(row.id)
                }
                .id(row.id)
                .task(id: row.id) { await model.findSteps(row.id) }
            }
            HStack(spacing: 10) {
                // With all of them in place, the next page comes by itself.
                if !model.doneByHand.isEmpty {
                    Button("Done") { model.finishByHand() }.buttonStyle(SetupButtonStyle())
                }
                Button("Back") { Task { await model.leaveByHand() } }.buttonStyle(SetupButtonStyle())
                if model.isLeavingByHand { ProgressView("Checking…").controlSize(.small) }
            }
        }
        .disabled(model.isLeavingByHand)
        .padding(.init(top: 28, leading: 32, bottom: 28, trailing: 32))
    }
}

private struct ServiceByHand: View {
    var row: SetupModel.Row
    /// Nil while we look.
    var guide: Result<HandGuide, any Error>?
    /// Nil before the first check.
    var problems: [String]?
    var check: () async -> Void
    @State private var isChecking = false
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch guide {
                    case nil: Text("Looking…")
                    case .failure(let problem): Text(problem.localizedDescription)
                    case .success(let guide) where guide.steps.isEmpty:
                        Text("All lines are in place already. Press “Check” to finish.")
                    case .success(let guide):
                        ForEach(Array(guide.steps.enumerated()), id: \.offset) { index, step in
                            if index == 0 || guide.steps[index - 1].file != step.file { FileByHand(file: step.file) }
                            StepByHand(number: index + 1, step: step)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Below the steps, so that it is always in view.
            HStack(spacing: 10) {
                Button("Check") {
                    Task {
                        isChecking = true
                        await check()
                        isChecking = false
                    }
                }
                .buttonStyle(SetupButtonStyle(isMain: true))
                .disabled(isChecking)
                .accessibilityLabel("Check \(row.setup.service.displayName)")
                Text(result).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var result: String {
        if isChecking { return "Looking…" }
        guard let problems else { return "Save the file first" }
        return problems.isEmpty ? row.words : problems.joined(separator: "\n")
    }
}

private struct FileByHand: View {
    var file: URL
    @Environment(\.look) private var look

    var body: some View {
        HStack(spacing: 10) {
            Text(file.pathForPeople).font(look.type.strong)
            Button("Show in Finder") {
                // Or the nearest folder, because the file may not be there yet.
                var place = file
                while !FileManager.default.fileExists(atPath: place.path(percentEncoded: false)),
                      place.pathComponents.count > 1 { place.deleteLastPathComponent() }
                NSWorkspace.shared.activateFileViewerSelecting([place])
            }
            .buttonStyle(SetupButtonStyle(isSmall: true))
        }
    }
}

private struct StepByHand: View {
    var number: Int
    var step: HandStep
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(number). \(step.place)").fixedSize(horizontal: false, vertical: true)
            if let text = step.text {
                ScrollView([.horizontal, .vertical]) {
                    Text(text)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .fixedSize()
                        .padding(10)
                }
                .frame(maxWidth: .infinity, maxHeight: 130, alignment: .leading)
                .background(look.palette.panel, in: .rect(cornerRadius: 8))
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .buttonStyle(SetupButtonStyle(isSmall: true))
                .accessibilityLabel("Copy the text of step \(number)")
            }
        }
    }
}
