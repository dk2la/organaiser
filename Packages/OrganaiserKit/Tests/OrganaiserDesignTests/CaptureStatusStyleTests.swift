import OrganaiserCore
import OrganaiserDesign
import Testing

/// Capture history and the offline queue mark each Capture's status with a pill, so pending and failed
/// Captures stand out (prototype `capturesView()`: queued orange, transcribed blue, processed green).
struct CaptureStatusStyleTests {
    @Test(arguments: [
        (CaptureStatus.queued, "Queued", PillStyle.dueSoon),
        (.transcribed, "Transcribed", .planned),
        (.processed, "Processed", .success),
        (.transcriptionFailed(reason: "No network"), "Transcription failed", .overdue),
        (.failed(reason: "The LLM did not answer"), "Proposals failed", .overdue)
    ])
    func eachStatusHasItsPill(status: CaptureStatus, title: String, style: PillStyle) {
        let pill = CaptureStatusStyle.pill(for: status)
        #expect(pill.text == title)
        #expect(pill.style == style)
    }

    @Test func failedStatusesUseTheWarningSymbol() {
        let warning = "exclamationmark.triangle.fill"
        #expect(CaptureStatusStyle.pill(for: .failed(reason: "x")).systemImage == warning)
        #expect(CaptureStatusStyle.pill(for: .transcriptionFailed(reason: "x")).systemImage == warning)
    }

    @Test func pendingProposalsGetTheirOwnPill() throws {
        #expect(CaptureStatusStyle.pendingProposalsPill(count: 0) == nil)
        let one = try #require(CaptureStatusStyle.pendingProposalsPill(count: 1))
        #expect(one.text == "1 to review")
        #expect(one.style == .planned)
        #expect(CaptureStatusStyle.pendingProposalsPill(count: 3)?.text == "3 to review")
    }
}
