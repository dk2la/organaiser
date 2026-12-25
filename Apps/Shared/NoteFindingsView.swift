import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Tasks and Events found in a Note, under its text (redesign prototype `.found`): one row each. A click adds the
/// item, and opens it once it is added. It also tells how far AI is with a dictation, which it looks through too.
struct NoteFindingsView: View {
    let page: NotePageModel
    let handlers: NotePageView.Handlers

    private var found: NoteFindingsModel { page.found }
    private var dictation: NoteDictationModel { page.dictation }

    var body: some View {
        if isShown {
            VStack(alignment: .leading, spacing: 0) {
                if isWorking { working } else if !found.rows.isEmpty { summary }
                if let problem = dictation.problem {
                    NoteFindingProblem(problem: problem, isDictation: true, tryAgain: handlers.finishDictation)
                }
                if let problem { NoteFindingProblem(problem: problem, tryAgain: handlers.find) }
                if tellsNothing { line(found.rows.isEmpty ? "Nothing to turn into Tasks yet" : "Nothing new to add") }
                ForEach(found.rows) { row in
                    if row.id == found.editedID {
                        NoteFindingEditor(found: found)
                    } else {
                        rowView(row)
                    }
                }
                if !found.leftOut.isEmpty, found.countLeft > 0 || found.rows.isEmpty {
                    RejectedCallsView(calls: found.leftOut)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.textSecondary.color)
                        .padding(.top, Spacing.medium)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 13)
            .edgeLine(.top)
            .padding(.top, 28)
        }
    }

    private var isShown: Bool {
        isWorking || dictation.problem != nil || problem != nil || !found.rows.isEmpty || !found.leftOut.isEmpty
            || tellsNothing
    }

    private var isWorking: Bool { found.isFinding || dictation.isCleaning }

    /// Why nothing was found, unless the line about the dictation says the same.
    private var problem: NoteFindingsModel.Problem? {
        guard let problem = found.problem else { return nil }
        return problem.message == dictation.reason ? nil : problem
    }

    /// The Notes screen of the Mac says it at the bottom of the window.
    private var tellsNothing: Bool { found.foundNothing && !handlers.isNotesScreen }

    // MARK: The line above the rows

    private var working: some View {
        HStack(spacing: Spacing.medium) {
            ProgressView().controlSize(.small)
            Text(dictation.isCleaning
                ? "Cleaning up the text and looking for Tasks and Events…" : "Looking for Tasks and Events…")
        }
        .font(ControlFont.small)
        .foregroundStyle(ColorRole.textSecondary.color)
        .frame(minHeight: Self.headerHeight)
        .padding(.bottom, Spacing.xSmall)
    }

    private var summary: some View {
        HStack(spacing: Spacing.mediumPlus) {
            Text(found.countLeft > 0 ? "\(found.countLeft) found in this note" : "All added")
                .frame(maxWidth: .infinity, alignment: .leading)
            if found.countLeft > 0 {
                Button(Self.addAllTitle, action: handlers.addAll)
                    .buttonStyle(AppButtonStyle(isQuiet: true))
            }
        }
        .font(ControlFont.small)
        .foregroundStyle(ColorRole.textSecondary.color)
        .frame(minHeight: found.countLeft > 0 ? Self.headerHeight : Self.textHeight)
        .padding(.bottom, Spacing.xSmall)
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(ControlFont.small)
            .foregroundStyle(ColorRole.textSecondary.color)
            .padding(.bottom, Spacing.xSmall)
    }

    // MARK: The rows

    private func rowView(_ row: NoteFindingsModel.Row) -> some View {
        let content = NoteFindingContent(row, noteProjectKey: page.project?.key, days: .current())
        return NoteFindingRow(content, isHighlighted: handlers.isNotesScreen && row.id == found.highlightedID) {
            if !row.isAdded {
                IconButton("Edit", systemImage: "pencil") { found.startEditing(row.id) }
                IconButton("Dismiss", systemImage: "xmark") { dismiss(row) }
            }
        }
        .onTapGesture { choose(row) }
        .contextMenu {
            Button(row.isAdded ? "Open" : "Add") { choose(row) }
            if !row.isAdded {
                Button("Edit") { found.startEditing(row.id) }
                Button("Dismiss") { dismiss(row) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(row.isAdded ? "Opens it" : "Adds it")
        .accessibilityAction { choose(row) }
        .id(row.id)
    }

    private func choose(_ row: NoteFindingsModel.Row) {
        if row.isAdded { handlers.open(row) } else { _Concurrency.Task { await found.add(row.id) } }
    }

    private func dismiss(_ row: NoteFindingsModel.Row) {
        _Concurrency.Task { await found.dismiss(row.id) }
    }

    /// As high as the button in it.
    private static let headerHeight: CGFloat = 28
    private static let textHeight: CGFloat = 19.5
    #if os(macOS)
    private static let addAllTitle = "Add all ⌘↩"
    #else
    private static let addAllTitle = "Add all"
    #endif
}

/// Why nothing was found or added, or what is missing of a dictation, on one line, with the way to fix it. The Note is
/// as it was.
private struct NoteFindingProblem: View {
    let problem: NoteFindingsModel.Problem
    /// A dictation is finished only when the user asks for it, also after the key is there.
    var isDictation = false
    let tryAgain: () -> Void
    #if os(macOS)
    @Environment(AppNavigator.self) private var navigator
    #else
    @State private var settings: CaptureSettingsModel?
    #endif

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Text(problem.message)
                .foregroundStyle(ColorRole.textSecondary.color)
            Group {
                fix
                if isDictation, problem.fix == .openSettings { tryAgainButton }
            }
            .buttonStyle(LinkButtonStyle())
            .fixedSize()
        }
        .font(ControlFont.small)
        .padding(.bottom, Spacing.xSmall)
    }

    @ViewBuilder private var fix: some View {
        switch problem.fix {
        case .tryAgain?: tryAgainButton
        case .openSettings?:
            #if os(macOS)
            Button("Open Settings") { navigator.open(settings: .voice) }
            #else
            Button("Open Settings") { settings = AppDependencies.makeCaptureSettings() }
                .sheet(isPresented: Binding { settings != nil } set: { if !$0 { settings = nil } }) {
                    if let settings {
                        NavigationStack {
                            CaptureSettingsView(settings: settings)
                                .navigationTitle(SettingsPage.voice.title)
                                .toolbar { Button("Done") { self.settings = nil } }
                        }
                    }
                }
            #endif
        case nil: EmptyView()
        }
    }

    private var tryAgainButton: some View { Button("Try Again", action: tryAgain) }
}

/// The tool calls that could not be used, so nothing is silently lost.
private struct RejectedCallsView: View {
    let calls: [RejectedToolCall]

    var body: some View {
        DisclosureGroup("Left out (\(calls.count))") {
            ForEach(Array(calls.enumerated()), id: \.offset) { _, call in
                VStack(alignment: .leading, spacing: Spacing.tiny) {
                    Text(call.reason)
                    Text("\(call.name) \(call.arguments)")
                        .font(.caption.monospaced())
                        .foregroundStyle(ColorRole.textSecondary.color)
                        .lineLimit(2)
                }
            }
        }
    }
}
