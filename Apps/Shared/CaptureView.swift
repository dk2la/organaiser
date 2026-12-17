import OrganaiserCore
import SwiftUI

/// Capture from a typed or pasted transcript: one LLM call turns it into Proposals, shown as
/// cards the user confirms or discards. (#27 adds recording; the typed entry stays for debugging.)
struct CaptureView: View {
    @State private var model: CaptureModel

    init(commands: CommandLayer) {
        _model = State(initialValue: CaptureModel(service: AppDependencies.makeCaptureService(commands: commands)))
    }

    var body: some View {
        Form {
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
                Text("Transcript")
            } footer: {
                Text("Type or paste what you would say. Each thing in it becomes a Proposal.")
            }

            if let message = model.errorMessage {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                    if model.canRetry {
                        Button("Retry") { _Concurrency.Task { await model.retry() } }
                    }
                }
            }

            if let capture = model.capture {
                CaptureSection(capture: capture, model: model)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(Area.capture.title)
        .task { await model.load() }
    }
}

/// The shown Capture: its transcript and one card per Proposal.
private struct CaptureSection: View {
    let capture: Capture
    let model: CaptureModel

    var body: some View {
        Section {
            Text(capture.transcript)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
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
        }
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
