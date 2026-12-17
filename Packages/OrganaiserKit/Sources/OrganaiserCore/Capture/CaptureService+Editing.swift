import Foundation

/// What a Proposal's fields can be set to in the editor.
public struct ProposalEditingChoices: Hashable, Sendable {
    public var projects: [Project]
    /// Writable calendars, sorted by title.
    public var calendars: [CalendarInfo]

    public init(projects: [Project] = [], calendars: [CalendarInfo] = []) {
        self.projects = projects
        self.calendars = calendars
    }
}

/// Editing a Proposal before it is confirmed: its fields or its type.
extension CaptureService {
    /// Replaces what a pending Proposal will run, e.g. after the user fixed a misheard title or
    /// changed its type. The LLM's original is kept, so confirming marks it edited-and-confirmed.
    /// The command layer checks the edited command when the Proposal is confirmed.
    /// From a Note only Tasks are generated: they stay Tasks and keep their link to the Note.
    public func edit(
        _ proposalID: Proposal.ID, in captureID: Capture.ID, to command: ProposedCommand
    ) async throws(CaptureError) -> Capture {
        let proposal = try await pendingProposal(proposalID, in: captureID)
        guard !applying.contains(proposalID) else { throw .alreadyDecided(.confirmed) }
        var edited = command
        if let noteID = try await capture(captureID).noteID {
            guard case .createTask(var task) = command else {
                throw .cannotChangeType(from: proposal.command.type, into: command.type)
            }
            task.note = noteID
            edited = .createTask(task)
        }
        return try await update(proposalID, in: captureID) { proposal in
            if proposal.proposedCommand == nil { proposal.proposedCommand = proposal.command }
            proposal.command = edited
        }
    }

    /// Changes a pending Proposal's type, e.g. a Task instead of an Event: the shared fields
    /// (title, day, Project, notes) carry over and the rest is dropped. An Event made from a
    /// Proposal without a day is all-day today.
    public func changeType(
        of proposalID: Proposal.ID, in captureID: Capture.ID, to type: ProposalType
    ) async throws(CaptureError) -> Capture {
        let proposal = try await pendingProposal(proposalID, in: captureID)
        let today = Day(containing: clock.now, in: clock.timeZone)
        guard let changed = proposal.command.changingType(to: type, today: today, timeZone: clock.timeZone) else {
            throw .cannotChangeType(from: proposal.command.type, into: type)
        }
        return try await edit(proposalID, in: captureID, to: changed)
    }

    /// What the Proposal editor offers: the existing Projects (Capture never invents one) and the
    /// writable calendars for an Event. Without calendar access there are no calendars, so an
    /// Event goes into the default calendar for new Events.
    public func editingChoices() async -> ProposalEditingChoices {
        let projects = (try? await commands.execute(ListProjects(), as: .user)) ?? []
        let calendars = (try? await commands.execute(ListCalendars(), as: .user)) ?? []
        return ProposalEditingChoices(projects: projects, calendars: calendars.filter(\.isWritable))
    }
}
