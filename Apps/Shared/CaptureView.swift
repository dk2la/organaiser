import OrganaiserCore
import SwiftUI

/// Capture by voice (or from a typed or pasted transcript): one LLM call turns it into Proposals,
/// shown as cards the user confirms or discards.
struct CaptureView: View {
    @State private var model: CaptureModel

    init(commands: CommandLayer) {
        _model = State(initialValue: AppDependencies.makeCaptureModel(commands: commands))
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
                    Button("Make Proposals") {
                        _Concurrency.Task { await model.submit() }
                    }
                    .keyboardShortcut(.return, modifiers: .command)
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
                .keyboardShortcut("r", modifiers: .command)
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
                    discard: { _Concurrency.Task { await model.discard(proposal) } }
                )
            }
        } header: {
            Text("Capture of \(capture.createdAt.formatted(date: .abbreviated, time: .shortened))")
        } footer: {
            if !capture.createdItems.isEmpty {
                Text("Created from this Capture: \(capture.createdItems.map(\.label).joined(separator: ", "))")
            }
        }
    }
}

/// Every Capture on this device, newest first: its status and transcript. Choosing one shows it above.
private struct CaptureListSection: View {
    let model: CaptureModel

    var body: some View {
        Section("All Captures") {
            ForEach(model.captures) { capture in
                Button {
                    model.select(capture)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            CaptureStatusLabel(status: capture.status)
                            Spacer()
                            Text(capture.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(capture.transcript.isEmpty ? "Waiting to be transcribed" : capture.transcript)
                            .lineLimit(2)
                            .foregroundStyle(capture.transcript.isEmpty ? .secondary : .primary)
                        if !capture.createdItems.isEmpty {
                            Text(capture.createdItems.map(\.label).joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(model.capture?.id == capture.id ? Color.accentColor.opacity(0.12) : nil)
            }
        }
    }
}

/// A Capture's status as a short label: Queued, Transcribed, Processed or Failed.
struct CaptureStatusLabel: View {
    let status: CaptureStatus

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
    }

    private var title: String {
        switch status {
        case .queued: "Queued"
        case .transcriptionFailed: "Transcription failed"
        case .transcribed: "Transcribed"
        case .processed: "Processed"
        case .failed: "Proposals failed"
        }
    }

    private var symbol: String {
        switch status {
        case .queued: "tray.and.arrow.down"
        case .transcriptionFailed, .failed: "exclamationmark.triangle"
        case .transcribed: "text.quote"
        case .processed: "checkmark.circle"
        }
    }

    private var color: Color {
        switch status {
        case .queued, .transcribed: .secondary
        case .transcriptionFailed, .failed: .red
        case .processed: .green
        }
    }
}

/// On an item's detail: the Capture it was created from, so the user sees where it came from.
struct CaptureSourceSection: View {
    let source: Capture

    var body: some View {
        Section("From Capture") {
            Text(source.transcript)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            LabeledContent("Captured", value: source.createdAt.formatted(date: .abbreviated, time: .shortened))
        }
    }

    /// The Capture the item was created from on this device, if any.
    static func source(of itemID: UUID, commands: CommandLayer) async -> Capture? {
        try? await AppDependencies.makeCaptureService(commands: commands).capture(thatCreated: itemID)
    }
}

/// One Proposal: its type and fields, and Confirm / Discard while it is pending.
private struct ProposalCard: View {
    let proposal: Proposal
    let isBusy: Bool
    let confirm: () -> Void
    let discard: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Label(proposal.typeName, systemImage: "checklist")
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
            EmptyView()
        case .confirmed:
            Label(
                proposal.createdItem.map { "Created \($0.label)" } ?? "Confirmed",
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
        }
    }
}
