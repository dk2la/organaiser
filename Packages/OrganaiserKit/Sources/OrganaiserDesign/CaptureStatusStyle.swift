import OrganaiserCore

/// A Capture's status as a pill in Capture history and the offline queue (prototype `capturesView()`),
/// so queued and failed Captures stand out. Plain data; `Pill(title, style:, systemImage:)` shows it.
public struct CaptureStatusPill: Hashable, Sendable {
    public var title: String
    public var style: PillStyle
    public var symbol: String?

    public init(title: String, style: PillStyle, symbol: String? = nil) {
        self.title = title
        self.style = style
        self.symbol = symbol
    }
}

public enum CaptureStatusStyle {
    /// The pill for a Capture's status: queued orange, transcribed blue, processed green, failed red.
    public static func pill(for status: CaptureStatus) -> CaptureStatusPill {
        switch status {
        case .queued: CaptureStatusPill(title: "Queued", style: .dueSoon, symbol: "tray.and.arrow.down")
        case .transcribed: CaptureStatusPill(title: "Transcribed", style: .planned, symbol: "text.quote")
        case .processed: CaptureStatusPill(title: "Processed", style: .success, symbol: "checkmark")
        case .transcriptionFailed:
            CaptureStatusPill(title: "Transcription failed", style: .overdue, symbol: "exclamationmark.triangle.fill")
        case .failed:
            CaptureStatusPill(title: "Proposals failed", style: .overdue, symbol: "exclamationmark.triangle.fill")
        }
    }

    /// "n to review" for a Capture with Proposals still pending; nil when none are.
    public static func pendingProposalsPill(count: Int) -> CaptureStatusPill? {
        count > 0 ? CaptureStatusPill(title: "\(count) to review", style: .planned) : nil
    }
}
