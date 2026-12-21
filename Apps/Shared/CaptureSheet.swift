import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Capture sheet (prototype `.spot`): a top bar for the phase (recording with the live transcript,
/// making Proposals, or reviewing them), the transcript strip, then one Proposal card per Proposal.
/// The Capture screen and the Mac Capture window both show it.
struct CaptureSheet: View {
    let model: CaptureModel
    /// Closes the surrounding window, e.g. the Mac Capture window; nil where there is nothing to close.
    var done: (() -> Void)?
    @State private var editing: Proposal?
    /// The Proposal whose last Confirm, Edit or Discard failed, and the message: shown on its card.
    @State private var failure: (proposal: Proposal.ID, message: String)?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topBar
                .padding(.horizontal, Spacing.xLarge)
                .padding(.vertical, Spacing.large + Spacing.tiny)
            Divider()
            messages
            transcriptStrip
            if let capture = model.capture, !isBusyRecording {
                proposals(of: capture)
            }
        }
        .background(ColorRole.spotlight.color)
        .sheet(item: $editing) { proposal in
            ProposalEditor(proposal: proposal, model: ProposalEditRecorder(model: model) { id, message in
                failure = message.map { (id, $0) }
            })
        }
        .onChange(of: model.capture?.id) { failure = nil }
    }

    private var isBusyRecording: Bool { model.isRecording || model.isFinishingRecording }

    // MARK: Top bar

    @ViewBuilder private var topBar: some View {
        HStack(alignment: .center, spacing: Spacing.large) {
            if model.isRecording || model.isFinishingRecording {
                RecordingIndicator(isActive: model.isRecording)
                liveTranscript
                Spacer(minLength: 0)
                if model.isFinishingRecording { ProcessingIndicator() }
                Button("Stop") { _Concurrency.Task { await model.stopRecording() } }
                    .buttonStyle(.borderedProminent)
                    .tint(ColorRole.capture.color)
                    .keyboardShortcut(.toggleRecording)
                    .disabled(model.isFinishingRecording)
            } else if model.isMakingProposals {
                ProcessingIndicator()
                Text("Turning your Capture into Proposals…")
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: Spacing.tiny) {
                    HStack(spacing: Spacing.medium) {
                        Text(model.capture == nil ? "Capture" : "Proposals from your Capture")
                            .font(TextRole.headline.font)
                        if let capture = model.capture { CaptureStatusLabel(status: capture.status) }
                    }
                    Text(subtitle)
                        .font(TextRole.footnote.font)
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
                Spacer(minLength: 0)
                if model.canRecord { recordButton }
                if let done {
                    Button(pendingCount > 0 ? "Review Later" : "Done", action: done)
                }
            }
        }
        .font(TextRole.body.font)
    }

    private var subtitle: String {
        guard let capture = model.capture else {
            return "Say several things at once; each becomes a Proposal."
        }
        if pendingCount > 0 {
            return "\(pendingCount) left to review · nothing is applied until you confirm"
        }
        return "Capture of \(capture.createdAt.formatted(date: .abbreviated, time: .shortened))"
    }

    private var recordButton: some View {
        Button {
            _Concurrency.Task { await model.startRecording() }
        } label: {
            Label("Capture", systemImage: "mic.fill")
        }
        .buttonStyle(.borderedProminent)
        .tint(ColorRole.capture.color)
        .keyboardShortcut(.toggleRecording)
        .disabled(model.isMakingProposals)
    }

    /// The settled words, then the partial guess in secondary; a placeholder before the first word.
    @ViewBuilder private var liveTranscript: some View {
        let live = model.liveTranscript
        if live.text.isEmpty {
            Text(model.isFinishingRecording ? "Finishing…" : "Listening… speak in English or Russian")
                .foregroundStyle(ColorRole.textSecondary.color)
        } else {
            let committed = live.committed.joined(separator: " ")
            let settled = committed.isEmpty || live.partial.isEmpty ? committed : committed + " "
            Text("\(settled)\(Text(live.partial).foregroundStyle(ColorRole.textSecondary.color))")
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .accessibilityLabel("Live transcript")
                .accessibilityValue(live.text)
        }
    }

    // MARK: Messages and transcript

    @ViewBuilder private var messages: some View {
        if let message = model.noticeMessage {
            Label(message, systemImage: "tray.and.arrow.down")
                .foregroundStyle(ColorRole.textSecondary.color)
                .padding(.horizontal, Spacing.xLarge)
                .padding(.vertical, Spacing.medium)
        }
        // An error from a card's action shows on that card; any other error shows here.
        if let message = model.errorMessage, failure?.message != message {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(ColorRole.danger.color)
                if model.isMicrophoneDenied, let url = CaptureView.microphoneSettingsURL {
                    Link("Open Privacy Settings", destination: url)
                }
            }
            .padding(.horizontal, Spacing.xLarge)
            .padding(.vertical, Spacing.medium)
        }
    }

    /// The soft strip under the top bar (prototype `.transcript`).
    @ViewBuilder private var transcriptStrip: some View {
        if let text = stripText {
            VStack(alignment: .leading, spacing: 0) {
                Text(text)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.textTranscript.color)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Spacing.xLarge)
                    .padding(.vertical, Spacing.medium + Spacing.tiny)
                    .background(ColorRole.surface.color)
                Divider()
            }
            .id(model.capture?.id)
            .captureAppearance()
        }
    }

    private var stripText: String? {
        if isBusyRecording {
            return model.isRecordingOffline
                ? "You are offline: the Capture will be queued."
                : "Live transcript. Say several things at once; each becomes a Proposal."
        }
        guard let capture = model.capture else { return nil }
        if capture.transcript.isEmpty {
            return "Audio queued on this device; it is transcribed when you are back online."
        }
        return "“\(capture.transcript)”"
    }

    // MARK: Proposals

    private var pendingCount: Int {
        model.capture?.proposals.filter { $0.state == .pending }.count ?? 0
    }

    @ViewBuilder private func proposals(of capture: Capture) -> some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if let reason = capture.status.failureReason {
                Label(reason, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(ColorRole.danger.color)
            }
            if model.canRetry {
                HStack {
                    Button(capture.status == .queued ? "Transcribe Now" : "Retry") {
                        _Concurrency.Task { await model.retry() }
                    }
                    if model.isMakingProposals { ProcessingIndicator() }
                }
            }
            if capture.status == .processed, capture.proposals.isEmpty {
                Text("Nothing to propose in this Capture.")
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
            ForEach(Array(capture.proposals.enumerated()), id: \.element.id) { index, proposal in
                ProposalCard(
                    proposal: proposal,
                    isBusy: model.busyProposals.contains(proposal.id),
                    errorMessage: failure?.proposal == proposal.id ? failure?.message : nil,
                    confirm: { act(on: proposal) { await model.confirm(proposal) } },
                    edit: { editing = proposal },
                    discard: { act(on: proposal) { await model.discard(proposal) } }
                )
                .captureAppearance(index: index + 1)
            }
            if !capture.rejectedCalls.isEmpty {
                RejectedCallsView(calls: capture.rejectedCalls)
            }
            if !capture.createdItems.isEmpty {
                Text("Created from this Capture: \(capture.createdItems.map(\.label).joined(separator: ", "))")
                    .font(TextRole.footnote.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
            if pendingCount > 1 {
                HStack {
                    Spacer()
                    Button("Confirm All Remaining") { confirmAll(in: capture) }
                        .disabled(!model.busyProposals.isEmpty)
                }
            }
        }
        .padding(Spacing.large)
    }

    /// Runs a card's action and keeps its error on the card.
    private func act(on proposal: Proposal, _ action: @escaping () async -> Void) {
        _Concurrency.Task {
            await action()
            failure = model.errorMessage.map { (proposal.id, $0) }
        }
    }

    /// Confirms every pending Proposal in order; stops at the first that fails, which keeps its error.
    private func confirmAll(in capture: Capture) {
        let pending = capture.proposals.filter { $0.state == .pending }
        _Concurrency.Task {
            for proposal in pending {
                await model.confirm(proposal)
                if let message = model.errorMessage {
                    failure = (proposal.id, message)
                    return
                }
            }
            failure = nil
        }
    }
}

/// Passes the editor's save through to the model and reports whether it failed, so the error shows on
/// the edited Proposal's card.
@MainActor
private final class ProposalEditRecorder: ProposalEditing {
    let model: CaptureModel
    let report: (Proposal.ID, String?) -> Void

    init(model: CaptureModel, report: @escaping (Proposal.ID, String?) -> Void) {
        self.model = model
        self.report = report
    }

    func edit(_ proposal: Proposal, to command: ProposedCommand) async {
        await model.edit(proposal, to: command)
        report(proposal.id, model.errorMessage)
    }

    func editingChoices() async -> ProposalEditingChoices {
        await model.editingChoices()
    }
}
