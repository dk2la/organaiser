import OrganaiserCore
import SwiftUI

/// Every Capture on this device, newest first: its status and transcript. Choosing one shows it above.
struct CaptureListSection: View {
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
