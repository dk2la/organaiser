import Foundation
import Observation

/// The Capture screen as it sees the pipeline: a typed (or pasted) transcript goes in, the
/// latest Capture's Proposals come out as cards the user confirms or discards.
/// (#27 feeds the voice transcript into `transcript` and `submit()`.)
@MainActor
@Observable
public final class CaptureModel {
    private let service: CaptureService

    /// The text to make Proposals from.
    public var transcript = ""
    /// The Capture whose Proposals are shown.
    public private(set) var capture: Capture?
    /// True while the LLM call runs.
    public private(set) var isMakingProposals = false
    /// The last error, user-facing; cleared by the next successful step.
    public private(set) var errorMessage: String?
    /// Proposals being confirmed or discarded right now.
    public private(set) var busyProposals: Set<Proposal.ID> = []

    public init(service: CaptureService) {
        self.service = service
    }

    /// True when the shown Capture failed and can be sent again.
    public var canRetry: Bool {
        if case .failed = capture?.status { return !isMakingProposals }
        return false
    }

    /// Shows the latest Capture, e.g. when the screen opens.
    public func load() async {
        do {
            capture = try await service.captures().first
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Makes Proposals from `transcript`. The field is cleared once the Capture is kept.
    public func submit() async {
        guard !isMakingProposals else { return }
        isMakingProposals = true
        defer { isMakingProposals = false }
        do {
            capture = try await service.capture(transcript: transcript)
            transcript = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            // A failed LLM call still keeps the Capture: show it so it can be retried.
            if case CaptureError.proposalsFailed = error {
                capture = try? await service.captures().first
                transcript = ""
            }
        }
    }

    /// Sends the shown Capture to the LLM again.
    public func retry() async {
        guard let capture, !isMakingProposals else { return }
        isMakingProposals = true
        defer { isMakingProposals = false }
        do {
            self.capture = try await service.retry(capture.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            self.capture = (try? await service.captures())?.first { $0.id == capture.id } ?? capture
        }
    }

    /// Applies the Proposal as the user.
    public func confirm(_ proposal: Proposal) async {
        await decide(proposal) { service, proposalID, captureID in
            try await service.confirm(proposalID, in: captureID)
        }
    }

    /// Drops the Proposal.
    public func discard(_ proposal: Proposal) async {
        await decide(proposal) { service, proposalID, captureID in
            try await service.discard(proposalID, in: captureID)
        }
    }

    private func decide(
        _ proposal: Proposal,
        _ step: (CaptureService, Proposal.ID, Capture.ID) async throws -> Capture
    ) async {
        guard let capture, busyProposals.insert(proposal.id).inserted else { return }
        defer { busyProposals.remove(proposal.id) }
        do {
            self.capture = try await step(service, proposal.id, capture.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
