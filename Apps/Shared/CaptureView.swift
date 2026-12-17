import OrganaiserCore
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
            if model.canRecord {
                RecordSection(model: model)
            }

            Section {
                TextEditor(text: $model.transcript)
                    .frame(minHeight: 100)
                    .accessibilityLabel("Transcript")
                HStack {
                    if model.isMakingProposals { ProgressView().controlSize(.small) }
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

            if let message = model.noticeMessage {
                Section {
                    Label(message, systemImage: "tray.and.arrow.down")
                        .foregroundStyle(.secondary)
                }
            }

            if let message = model.errorMessage {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    if model.isMicrophoneDenied, let url = Self.microphoneSettingsURL {
                        Link("Open Privacy Settings", destination: url)
                    }
                }
            }

            if let capture = model.capture {
                CaptureSection(capture: capture, model: model)
            }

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

/// The Capture button and, while the user speaks, the live transcript.
private struct RecordSection: View {
    let model: CaptureModel

    var body: some View {
        Section {
            VStack(spacing: 12) {
                Button {
                    _Concurrency.Task {
                        if model.isRecording {
                            await model.stopRecording()
                        } else {
                            await model.startRecording()
                        }
                    }
                } label: {
                    Label(model.isRecording ? "Stop" : "Capture",
                          systemImage: model.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.title2)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(model.isRecording ? .red : .accentColor)
                .controlSize(.large)
                .keyboardShortcut(.toggleRecording)
                .disabled(model.isFinishingRecording || model.isMakingProposals)

                if model.isRecording || model.isFinishingRecording {
                    liveTranscript
                } else if model.isMakingProposals {
                    ProgressView("Making Proposals…")
                }
            }
            .padding(.vertical, 4)
        } footer: {
            Text("Speak in Russian, English or both. Stop when you are done; each thing you said becomes a Proposal.")
        }
    }

    /// The settled words, then a space before the partial guess.
    private var settled: String {
        let committed = model.liveTranscript.committed.joined(separator: " ")
        return committed.isEmpty || model.liveTranscript.partial.isEmpty ? committed : committed + " "
    }

    private var liveTranscript: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "waveform")
                    .symbolEffect(.variableColor.iterative, isActive: model.isRecording)
                Text(model.isFinishingRecording ? "Finishing…" : "Listening…")
                Spacer()
                if model.isFinishingRecording { ProgressView().controlSize(.small) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Text("\(settled)\(Text(model.liveTranscript.partial).foregroundStyle(.secondary))")
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .accessibilityLabel("Live transcript")
                .accessibilityValue(model.liveTranscript.text)
        }
    }
}

/// The shown Capture: its transcript and one card per Proposal.
private struct CaptureSection: View {
    let capture: Capture
    let model: CaptureModel
    @State private var editing: Proposal?

    var body: some View {
        Section {
            CaptureStatusLabel(status: capture.status)
            if capture.transcript.isEmpty {
                Text("The recording waits on this device and is transcribed when the network returns.")
                    .foregroundStyle(.secondary)
            } else {
                Text(capture.transcript)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            if let reason = capture.status.failureReason {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            if model.canRetry {
                HStack {
                    Button(capture.status == .queued ? "Transcribe Now" : "Retry") {
                        _Concurrency.Task { await model.retry() }
                    }
                    if model.isMakingProposals { ProgressView().controlSize(.small) }
                }
            }
            if capture.status == .processed, capture.proposals.isEmpty {
                Text("Nothing to propose in this Capture.")
                    .foregroundStyle(.secondary)
            }
            ForEach(capture.proposals) { proposal in
                ProposalCard(
                    proposal: proposal,
                    isBusy: model.busyProposals.contains(proposal.id),
                    confirm: { _Concurrency.Task { await model.confirm(proposal) } },
                    edit: { editing = proposal },
                    discard: { _Concurrency.Task { await model.discard(proposal) } }
                )
            }
            if !capture.rejectedCalls.isEmpty {
                RejectedCallsView(calls: capture.rejectedCalls)
            }
        } header: {
            Text("Capture of \(capture.createdAt.formatted(date: .abbreviated, time: .shortened))")
        } footer: {
            if !capture.createdItems.isEmpty {
                Text("Created from this Capture: \(capture.createdItems.map(\.label).joined(separator: ", "))")
            }
        }
        .sheet(item: $editing) { proposal in
            ProposalEditor(proposal: proposal, model: model)
        }
    }
}

/// One Proposal: its type and fields, and Confirm / Edit / Discard while it is pending.
private struct ProposalCard: View {
    let proposal: Proposal
    let isBusy: Bool
    let confirm: () -> Void
    let edit: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Label(proposal.typeName, systemImage: proposal.command.systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                stateBadge
            }
            Text(proposal.title)
                .font(.headline)
                .strikethrough(proposal.state == .discarded)
            ForEach(fields, id: \.name) { field in
                LabeledContent(field.name, value: field.value)
                    .font(.callout)
            }
            if proposal.state == .pending {
                HStack {
                    Button("Confirm", action: confirm)
                        .buttonStyle(.borderedProminent)
                    Button("Edit", action: edit)
                        .buttonStyle(.bordered)
                    Button("Discard", role: .destructive, action: discard)
                        .buttonStyle(.bordered)
                    if isBusy { ProgressView().controlSize(.small) }
                }
                .disabled(isBusy)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var stateBadge: some View {
        switch proposal.state {
        case .pending:
            if proposal.isEdited {
                Label("Edited", systemImage: "pencil")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .confirmed, .editedAndConfirmed:
            Label(
                (proposal.createdItem?.confirmation ?? "Confirmed")
                    + (proposal.state == .editedAndConfirmed ? " (edited)" : ""),
                systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .discarded:
            Label("Discarded", systemImage: "xmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// The fields shown under the title.
    private var fields: [(name: String, value: String)] {
        switch proposal.command {
        case .createTask(let command):
            [("Project", command.projectKey ?? "None")]
                + (command.deadline.map { [("Deadline", $0.shownDay)] } ?? [])
                + (command.plannedDate.map { [("Planned date", $0.shownDay)] } ?? [])
        case .createEvent(let command):
            [("When", command.shownTime)]
                + (command.calendarID == nil ? [("Calendar", "Default for new Events")] : [])
                + (command.notes.map { [("Notes", $0)] } ?? [])
        case .createNote(let command):
            [("Project", command.projectKey ?? "None")] + (command.body.map { [("Text", $0)] } ?? [])
        case .setTaskDeadline(let command):
            [("Deadline", command.deadline?.shownDay ?? "None")]
        case .setTaskPlannedDate(let command):
            [("Planned date", command.plannedDate?.shownDay ?? "None")]
        case .createProject(let command):
            [("Project key", command.key)]
                + (command.starterTasks.map { [("Starter Tasks", $0.joined(separator: "\n"))] } ?? [])
        }
    }
}

/// The tool calls Capture refused, so nothing is silently lost.
private struct RejectedCallsView: View {
    let calls: [RejectedToolCall]

    var body: some View {
        DisclosureGroup("Left out (\(calls.count))") {
            ForEach(Array(calls.enumerated()), id: \.offset) { _, call in
                VStack(alignment: .leading, spacing: 2) {
                    Text(call.reason)
                    Text("\(call.name) \(call.arguments)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .font(.callout)
    }
}

private extension ProposedCommand {
    /// The symbol shown next to the Proposal's type.
    var systemImage: String {
        switch self {
        case .createTask: "checklist"
        case .createEvent: "calendar"
        case .createNote: "note.text"
        case .setTaskDeadline: "flag"
        case .setTaskPlannedDate: "calendar.badge.clock"
        case .createProject: "folder"
        }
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
