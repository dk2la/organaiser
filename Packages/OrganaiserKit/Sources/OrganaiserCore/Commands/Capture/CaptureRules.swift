import Foundation

extension Capture {
    /// How the Activity log names the Capture: `Capture “Buy milk, call…”`, or what was found in a Note:
    /// `Proposals from Note “Garden”`.
    public var readableName: String {
        let shortened = transcript.count > 60 ? transcript.prefix(60) + "…" : transcript
        if isDictation { return transcript.isEmpty ? "Dictation (audio waiting)" : "Dictation “\(shortened)”" }
        let firstLine = transcript.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        if noteID != nil { return "Proposals from Note “\(firstLine)”" }
        guard !transcript.isEmpty else { return "Capture (audio waiting to be transcribed)" }
        return "Capture “\(shortened)”"
    }

    /// Records what the LLM made: new pending Proposals replace the pending ones the user did not edit
    /// (decided and edited Proposals stay), or the Capture is marked failed.
    mutating func record(_ outcome: CapturePipeline.ProposalOutcome) {
        switch outcome {
        case .made(let reading):
            proposals.removeAll { $0.state == .pending && !$0.isEdited }
            proposals += reading.proposals
            rejectedCalls = reading.rejectedCalls
            status = .processed
        case .failed(let reason):
            status = .failed(reason: reason)
        }
    }

    /// The pending Proposal with this id.
    func pendingProposal(_ id: Proposal.ID) throws(CommandError) -> Proposal {
        guard let found = proposal(id) else { throw .capture(.proposalNotFound) }
        guard found.state == .pending else { throw .capture(.alreadyDecided(found.state)) }
        return found
    }

    /// Changes the Proposal with this id in place.
    mutating func updateProposal(_ id: Proposal.ID, _ change: (inout Proposal) -> Void) {
        guard let index = proposals.firstIndex(where: { $0.id == id }) else { return }
        change(&proposals[index])
    }
}

extension TrackerState {
    /// The Capture (or what was found in a Note) with this id.
    func requireCapture(_ id: Capture.ID) throws(CommandError) -> Capture {
        guard let capture = captures[id] else { throw .capture(.captureNotFound) }
        return capture
    }

    /// Captures of the user's words (`note` nil) or what was found in that Note, newest first.
    func captures(fromNote note: Note.ID?) -> [Capture] {
        captures.values
            .filter { $0.noteID == note }
            .sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }
}
