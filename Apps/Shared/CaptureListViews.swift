import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Every Capture, from all devices, newest first: its status and transcript. Choosing one shows it above.
struct CaptureListSection: View {
    let model: CaptureModel

    var body: some View {
        Section("All Captures") {
            ForEach(model.captures) { capture in
                Button {
                    model.select(capture)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: Spacing.xSmall) {
                            CaptureStatusLabel(status: capture.status)
                            if let pending = CaptureStatusStyle.pendingProposalsPill(count: pendingCount(of: capture)) {
                                Pill(pending.title, style: pending.style)
                            }
                            Spacer()
                            Text(capture.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(TextRole.caption.font)
                                .foregroundStyle(ColorRole.textSecondary.color)
                        }
                        Text(capture.transcript.isEmpty
                             ? "Audio queued on this device; waiting for the network." : capture.transcript)
                            .lineLimit(2)
                            .foregroundStyle((capture.transcript.isEmpty ? ColorRole.textSecondary : .text).color)
                        if !capture.createdItems.isEmpty {
                            Text(capture.createdItems.map(\.label).joined(separator: ", "))
                                .font(TextRole.caption.font)
                                .foregroundStyle(ColorRole.textSecondary.color)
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

    private func pendingCount(of capture: Capture) -> Int {
        capture.proposals.filter { $0.state == .pending }.count
    }
}

/// A Capture's status as a pill: Queued, Transcribed, Processed or Failed.
struct CaptureStatusLabel: View {
    let status: CaptureStatus

    var body: some View {
        let pill = CaptureStatusStyle.pill(for: status)
        Pill(pill.title, style: pill.style, systemImage: pill.symbol)
    }
}

/// On an item's detail: the Capture it was created from, so the user sees where it came from.
struct CaptureSourceSection: View {
    let source: Capture

    var body: some View {
        Section("From Capture") {
            Text(source.transcript)
                .foregroundStyle(ColorRole.textTranscript.color)
                .textSelection(.enabled)
            LabeledContent("Captured", value: source.createdAt.formatted(date: .abbreviated, time: .shortened))
        }
    }
}
