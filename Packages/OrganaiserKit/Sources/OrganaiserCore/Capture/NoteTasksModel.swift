import Foundation
import Observation

/// "Generate Tasks" on a Note: sends the Note to the LLM and shows the latest Task Proposals made from
/// it as cards the user confirms or discards, through the same Proposal flow as Capture.
@MainActor
@Observable
public final class NoteTasksModel {
    private let service: CaptureService
    public let noteID: Note.ID

    /// The latest Task generation from this Note; nil before the first one.
    public private(set) var batch: Capture?
    public private(set) var isGenerating = false
    /// The last error, user-facing English.
    public private(set) var errorMessage: String?
    /// Proposals being confirmed or discarded right now.
    public private(set) var busyProposals: Set<Proposal.ID> = []

    public init(service: CaptureService, noteID: Note.ID) {
        self.service = service
        self.noteID = noteID
    }

    /// True when the shown generation failed and can be sent again.
    public var canRetry: Bool {
        if case .failed = batch?.status { return !isGenerating }
        return false
    }

    /// Shows the latest Task Proposals of the Note, e.g. when the Note opens.
    public func load() async {
        do {
            batch = try await service.taskProposals(forNote: noteID).first
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Generates Task Proposals from the Note's current text.
    public func generate() async {
        guard !isGenerating else { return }
        isGenerating = true
        defer { isGenerating = false }
        do {
            batch = try await service.generateTasks(fromNote: noteID)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            await load()
        }
    }

    /// Sends the shown generation to the LLM again.
    public func retry() async {
        guard let batch, !isGenerating else { return }
        isGenerating = true
        defer { isGenerating = false }
        do {
            self.batch = try await service.retry(batch.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
            await load()
        }
    }

    /// Creates the Task as the user; it links back to the Note.
    public func confirm(_ proposal: Proposal) async {
        await decide(proposal) { service, proposalID, batchID in
            try await service.confirm(proposalID, in: batchID)
        }
    }

    /// Replaces what the Task Proposal will create with the user's edit; it stays a Task from the Note.
    public func edit(_ proposal: Proposal, to command: ProposedCommand) async {
        await decide(proposal) { service, proposalID, batchID in
            try await service.edit(proposalID, in: batchID, to: command)
        }
    }

    /// The Projects the Proposal editor offers.
    public func editingChoices() async -> ProposalEditingChoices {
        await service.editingChoices()
    }

    /// Drops the Proposal.
    public func discard(_ proposal: Proposal) async {
        await decide(proposal) { service, proposalID, batchID in
            try await service.discard(proposalID, in: batchID)
        }
    }

    private func decide(
        _ proposal: Proposal,
        _ step: (CaptureService, Proposal.ID, Capture.ID) async throws -> Capture
    ) async {
        guard let batch, busyProposals.insert(proposal.id).inserted else { return }
        defer { busyProposals.remove(proposal.id) }
        do {
            self.batch = try await step(service, proposal.id, batch.id)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
