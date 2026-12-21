import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Capture by voice (or from a typed or pasted transcript): one LLM call turns it into Proposals,
/// shown as cards the user confirms or discards.
struct CaptureView: View {
    @State private var model: CaptureModel
    @Environment(\.scenePhase) private var scenePhase
    private let launcher = CaptureLauncher.shared

    init(commands: CommandLayer) {
        self.init(model: AppDependencies.makeCaptureModel(commands: commands))
    }

    /// Shows an existing Capture flow, e.g. the Mac Capture window's.
    init(model: CaptureModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        Form {
            Section {
                CaptureSheet(model: model)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(ColorRole.spotlight.color)
            }

            TypedCaptureSection(model: model)

            if !model.captures.isEmpty {
                CaptureListSection(model: model)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Area.capture.title)
        .task {
            await model.load()
            await model.observeChanges()
        }
        // A Capture started from outside the screen (iPhone App Intent, widget): record once the
        // app is in the foreground, the only time iOS lets it use the microphone.
        .onChange(of: launcher.hasPendingStart, initial: true) { startRecordingIfRequested() }
        .onChange(of: scenePhase) { startRecordingIfRequested() }
    }

    private func startRecordingIfRequested() {
        guard scenePhase == .active, launcher.hasPendingStart else { return }
        _Concurrency.Task { await model.startRecording(ifRequestedBy: launcher) }
    }
}

extension CaptureView {
    /// Where the user turns microphone access back on.
    static var microphoneSettingsURL: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }
}

/// "Or type it": a typed or pasted transcript becomes Proposals like a spoken one.
struct TypedCaptureSection: View {
    @Bindable var model: CaptureModel

    var body: some View {
        Section {
            TextEditor(text: $model.transcript)
                .frame(minHeight: 100)
                .accessibilityLabel("Transcript")
            HStack {
                if model.isMakingProposals { ProcessingIndicator() }
                Spacer()
                Button(AppAction.makeProposals.title) {
                    _Concurrency.Task { await model.submit() }
                }
                .keyboardShortcut(.makeProposals)
                .disabled(model.isMakingProposals
                    || model.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        } header: {
            Text("Or type it")
        } footer: {
            Text("Type or paste what you would say. Each thing in it becomes a Proposal.")
        }
    }
}

/// One Proposal on the shared card: its type and fields, Confirm / Edit / Discard while it is pending,
/// and the error of the user's last action on it.
struct ProposalCard: View {
    let proposal: Proposal
    let isBusy: Bool
    var errorMessage: String?
    let confirm: () -> Void
    let edit: () -> Void
    let discard: () -> Void

    init(
        proposal: Proposal, isBusy: Bool, errorMessage: String? = nil,
        confirm: @escaping () -> Void, edit: @escaping () -> Void, discard: @escaping () -> Void
    ) {
        self.proposal = proposal
        self.isBusy = isBusy
        self.errorMessage = errorMessage
        self.confirm = confirm
        self.edit = edit
        self.discard = discard
    }

    var body: some View {
        ProposalCardLayout(
            type: proposal.command.type,
            title: proposal.title,
            fields: fields + (proposal.createdItem.map { [ProposalField("Created", $0.label)] } ?? []),
            state: proposal.state,
            isEdited: proposal.isEdited,
            errorMessage: errorMessage
        ) {
            Button("Confirm", action: confirm)
                .buttonStyle(.borderedProminent)
            Button("Edit", action: edit)
            Button("Discard", role: .destructive, action: discard)
            if isBusy { ProgressView().controlSize(.small) }
        }
        .controlSize(.small)
        .disabled(isBusy)
    }

    /// The details under the title.
    private var fields: [ProposalField] {
        switch proposal.command {
        case .createTask(let command):
            [ProposalField("Project", command.projectKey ?? "None")]
                + (command.deadline.map { [ProposalField("Deadline", $0.shownDay)] } ?? [])
                + (command.plannedDate.map { [ProposalField("Planned date", $0.shownDay)] } ?? [])
        case .createEvent(let command):
            [ProposalField("When", command.shownTime)]
                + (command.calendarID == nil ? [ProposalField("Calendar", "Default for new Events")] : [])
                + (command.notes.map { [ProposalField("Notes", $0)] } ?? [])
        case .createNote(let command):
            [ProposalField("Project", command.projectKey ?? "None")]
                + (command.body.map { [ProposalField("Text", $0)] } ?? [])
        case .createProject(let command):
            [ProposalField("Project key", command.key)]
                + (command.starterTasks.map { [ProposalField("Starter Tasks", $0.joined(separator: ", "))] } ?? [])
        }
    }
}

/// The tool calls Capture refused, so nothing is silently lost.
struct RejectedCallsView: View {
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
        .font(.callout)
    }
}

private extension Day {
    /// The day as shown on a card, e.g. "Fri, 18 Dec 2026".
    var shownDay: String {
        start(in: .current).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }
}

private extension CreateEvent {
    /// When the Event takes place, as shown on a card.
    var shownTime: String {
        if isAllDay {
            let first = Day(containing: start, in: .current)
            let last = Day(containing: end, in: .current).adding(days: -1)
            return first == last ? "\(first.shownDay), all day" : "\(first.shownDay) – \(last.shownDay), all day"
        }
        let from = start.formatted(date: .abbreviated, time: .shortened)
        return "\(from) – \(end.formatted(date: .omitted, time: .shortened))"
    }
}
