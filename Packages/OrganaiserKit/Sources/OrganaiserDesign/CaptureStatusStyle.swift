import OrganaiserCore

/// A Capture's status as a pill in Capture history and the offline queue (prototype `capturesView()`),
/// so queued and failed Captures stand out.
public enum CaptureStatusStyle {
    /// The pill for a Capture's status: queued orange, transcribed blue, processed green, failed red.
    public static func pill(for status: CaptureStatus) -> PillContent {
        switch status {
        case .queued: PillContent(text: "Queued", style: .dueSoon, systemImage: "tray.and.arrow.down")
        case .transcribed: PillContent(text: "Transcribed", style: .planned, systemImage: "text.quote")
        case .processed: PillContent(text: "Processed", style: .success, systemImage: "checkmark")
        case .transcriptionFailed:
            PillContent(text: "Transcription failed", style: .overdue, systemImage: "exclamationmark.triangle.fill")
        case .failed:
            PillContent(text: "Proposals failed", style: .overdue, systemImage: "exclamationmark.triangle.fill")
        }
    }

    /// "n to review" for a Capture with Proposals still pending; nil when none are.
    public static func pendingProposalsPill(count: Int) -> PillContent? {
        count > 0 ? PillContent(text: "\(count) to review", style: .planned) : nil
    }
}
