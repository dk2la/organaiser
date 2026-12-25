import Foundation

/// Applies a pending Proposal: runs its command and records what it created on the Capture, as one
/// change (one Activity log entry, undone together). The Actor is whoever confirms: confirming in the
/// app records the change as the user's.
public struct ConfirmProposal: Command {
    public static let name = "confirm_proposal"
    public static let summary = """
        Confirm a pending Proposal of a Capture: its item (Task, Event, Note or Project) is created and the \
        Capture records it. Get the ids from list_captures.
        """
    public static let argumentDescriptions = [
        "capture": "The id of the Capture (or of what was found in a Note).",
        "proposal": "The id of the pending Proposal."
    ]

    public var capture: Capture.ID
    public var proposal: Proposal.ID

    public init(capture: Capture.ID, proposal: Proposal.ID) {
        self.capture = capture
        self.proposal = proposal
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> Capture {
        let pending = try context.state.requireCapture(capture).pendingProposal(proposal)
        let item = try await pending.command.fitted(to: context.state).apply(in: &context)
        var decided = try context.state.requireCapture(capture)
        decided.updateProposal(proposal) { proposal in
            proposal.state = proposal.isEdited ? .editedAndConfirmed : .confirmed
            proposal.createdItem = item
        }
        context.state.captures[decided.id] = decided
        return decided
    }
}

private extension ProposedCommand {
    /// The command with the labels its Task can have now: a label may be gone since the Proposal was made, or the
    /// user chose another Project.
    func fitted(to state: TrackerState) -> ProposedCommand {
        guard case .createTask(var command) = self, let labels = command.labels else { return self }
        let project = command.projectKey.flatMap(state.project(withKey:))?.id
        command.labels = state.labelIDs(labels, forTasksIn: project).map(\.uuidString)
        return .createTask(command)
    }
}

/// Drops a pending Proposal: nothing is created.
public struct DiscardProposal: Command {
    public static let name = "discard_proposal"
    public static let summary = "Discard a pending Proposal of a Capture: nothing is created."
    public static let argumentDescriptions = ConfirmProposal.argumentDescriptions

    public var capture: Capture.ID
    public var proposal: Proposal.ID

    public init(capture: Capture.ID, proposal: Proposal.ID) {
        self.capture = capture
        self.proposal = proposal
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        var decided = try context.state.requireCapture(capture)
        _ = try decided.pendingProposal(proposal)
        decided.updateProposal(proposal) { $0.state = .discarded }
        context.state.captures[decided.id] = decided
        return decided
    }
}

/// Replaces what a pending Proposal will run, e.g. after the user fixed a misheard title. The LLM's
/// original is kept, so confirming marks it edited-and-confirmed. What was found in a Note stays a Task or an Event,
/// and a Task keeps its link to the Note. Not an MCP tool (its argument is a whole command); the Agent uses
/// change_proposal_type, or discards and creates the item itself.
public struct EditProposal: Command {
    public static let name = "edit_proposal"

    public var capture: Capture.ID
    public var proposal: Proposal.ID
    public var command: ProposedCommand

    public init(capture: Capture.ID, proposal: Proposal.ID, command: ProposedCommand) {
        self.capture = capture
        self.proposal = proposal
        self.command = command
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        var edited = try context.state.requireCapture(capture)
        let pending = try edited.pendingProposal(proposal)
        var replacement = command
        if let noteID = edited.noteID {
            switch command {
            case .createTask(var task):
                task.note = noteID
                replacement = .createTask(task)
            case .createEvent: break
            case .createNote, .createProject:
                throw .capture(.cannotChangeType(from: pending.command.type, into: command.type))
            }
        }
        edited.updateProposal(proposal) { proposal in
            if proposal.proposedCommand == nil { proposal.proposedCommand = proposal.command }
            proposal.command = replacement
        }
        context.state.captures[edited.id] = edited
        return edited
    }
}

/// Changes a pending Proposal's type, e.g. a Task instead of an Event: the shared fields (title, day,
/// Project, notes) carry over and the rest is dropped.
public struct ChangeProposalType: Command {
    public static let name = "change_proposal_type"
    public static let summary = """
        Change the type of a pending Proposal of a Capture, e.g. a Task instead of an Event when the LLM misread \
        it. The title, day, Project and notes carry over; other fields are dropped. An Event made from a \
        Proposal without a day is all-day today. Nothing becomes a Project; a Proposal from a Note is a Task or an \
        Event.
        """
    public static let argumentDescriptions = [
        "capture": "The id of the Capture.",
        "proposal": "The id of the pending Proposal.",
        "type": "The new type."
    ]

    public var capture: Capture.ID
    public var proposal: Proposal.ID
    public var type: ProposalType

    public init(capture: Capture.ID, proposal: Proposal.ID, type: ProposalType) {
        self.capture = capture
        self.proposal = proposal
        self.type = type
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        let pending = try context.state.requireCapture(capture).pendingProposal(proposal)
        let today = Day(containing: context.now, in: context.timeZone)
        guard let changed = pending.command.changingType(to: type, today: today, timeZone: context.timeZone) else {
            throw .capture(.cannotChangeType(from: pending.command.type, into: type))
        }
        return try EditProposal(capture: capture, proposal: proposal, command: changed).execute(in: &context)
    }
}
