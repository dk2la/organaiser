import Foundation

extension Capture {
    /// How the Activity log names the Capture: `Capture “Buy milk, call…”`, or what was found in a Note:
    /// `Proposals from Note “Garden”`.
    public var readableName: String {
        let shortened = transcript.count > 60 ? transcript.prefix(60) + "…" : transcript
        if noteID == id { return transcript.isEmpty ? "Dictation (audio waiting)" : "Dictation “\(shortened)”" }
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

    /// Captures of the user's words that name no Note (`note` nil), or the one that Note was made of and what was found
    /// in it, newest first.
    func captures(fromNote note: Note.ID?) -> [Capture] {
        captures.values
            .filter { $0.noteID == note || $0.noteID == nil && $0.id == note }
            .sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
    }

    /// The Tasks that came from a Note (not in Trash), oldest first: those that name it, and those from Proposals of a
    /// Capture that names no Note, which do not.
    func tasks(fromNote note: Note.ID) -> [Task] {
        let created = Set(captures[note]?.createdItems.compactMap(\.itemID) ?? [])
        return tasks.values
            .filter { ($0.noteID == note || created.contains($0.id)) && !$0.isInTrash }
            .sorted { ($0.createdAt, $0.key.number) < ($1.createdAt, $1.key.number) }
    }

    /// The Note that a Task came from; nil when it has none, or the Note is gone or in Trash.
    func sourceNote(of task: Task) -> Note? {
        let id = task.noteID ?? captures.values.first { capture in
            capture.noteID == nil && capture.createdItems.contains { $0.itemID == task.id }
        }?.id
        return id.flatMap { notes[$0] }.flatMap { $0.isInTrash ? nil : $0 }
    }
}
