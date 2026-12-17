import Foundation

/// Why a Capture step failed. Messages are user-facing English.
public enum CaptureError: Error, Hashable, Sendable, LocalizedError {
    case emptyTranscript
    /// The LLM call failed; the Capture is kept with status `failed` and can be retried.
    case proposalsFailed(String)
    case captureNotFound
    case proposalNotFound
    /// The Proposal was already confirmed or discarded.
    case alreadyDecided(ProposalState)
    /// Applying the Proposal failed in the command layer; it stays pending.
    case command(CommandError)
    /// The Capture could not be loaded or saved.
    case storageFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyTranscript: "The transcript is empty."
        case .proposalsFailed(let reason): "Could not make Proposals: \(reason)"
        case .captureNotFound: "The Capture was not found."
        case .proposalNotFound: "The Proposal was not found."
        case .alreadyDecided(let state): "The Proposal was already \(state.rawValue)."
        case .command(let error): error.localizedDescription
        case .storageFailed(let reason): "Could not save the Capture: \(reason)"
        }
    }
}

/// The Capture pipeline after transcription (ADR 0003): one LLM call turns a transcript into
/// Proposals; confirming a Proposal runs its command on the command layer as the user,
/// and the Capture records what it created.
public actor CaptureService {
    private let commands: CommandLayer
    private let llm: any CaptureLLM
    private let store: any CaptureStore
    private let preferences: any CapturePreferencesStore
    private let clock: any WallClock
    /// Proposals being applied, so a double tap cannot create an item twice.
    private var applying: Set<Proposal.ID> = []

    public init(
        commands: CommandLayer,
        llm: any CaptureLLM,
        store: any CaptureStore,
        preferences: any CapturePreferencesStore,
        clock: any WallClock
    ) {
        self.commands = commands
        self.llm = llm
        self.store = store
        self.preferences = preferences
        self.clock = clock
    }

    /// Keeps the transcript as a new Capture and makes its Proposals. If the LLM call fails,
    /// the Capture is still kept (status `failed`) and the error is thrown; `retry` tries again.
    public func capture(transcript: String) async throws(CaptureError) -> Capture {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw .emptyTranscript }
        let capture = Capture(id: UUID(), transcript: text, createdAt: clock.now)
        try await save(capture)
        return try await makeProposals(for: capture)
    }

    /// Makes the Proposals of a Capture again, e.g. after the LLM call failed.
    /// Pending Proposals are replaced; decided ones are kept.
    public func retry(_ captureID: Capture.ID) async throws(CaptureError) -> Capture {
        try await makeProposals(for: capture(captureID))
    }

    /// Runs the Proposal's command as the user and records the created item on the Capture.
    public func confirm(_ proposalID: Proposal.ID, in captureID: Capture.ID) async throws(CaptureError) -> Capture {
        let proposal = try await pendingProposal(proposalID, in: captureID)
        guard applying.insert(proposalID).inserted else { throw .alreadyDecided(.confirmed) }
        defer { applying.remove(proposalID) }

        let item: CreatedItem
        do {
            item = try await apply(proposal.command)
        } catch {
            throw .command(error)
        }
        return try await update(proposalID, in: captureID) { proposal in
            proposal.state = .confirmed
            proposal.createdItem = item
        }
    }

    /// Drops the Proposal: nothing is created.
    public func discard(_ proposalID: Proposal.ID, in captureID: Capture.ID) async throws(CaptureError) -> Capture {
        _ = try await pendingProposal(proposalID, in: captureID)
        guard !applying.contains(proposalID) else { throw .alreadyDecided(.confirmed) }
        return try await update(proposalID, in: captureID) { $0.state = .discarded }
    }

    /// Sends the Note's title and text to the LLM, offering only `create_task`, and keeps the Task
    /// Proposals with the Note as their source. Confirmed Tasks link back to the Note and, unless the LLM
    /// chose another existing Project, go into the Note's Project. Like `capture`, a failed LLM call
    /// keeps the record (status `failed`) for `retry`.
    public func generateTasks(fromNote noteID: Note.ID) async throws(CaptureError) -> Capture {
        let details: NoteDetails
        do {
            details = try await commands.execute(GetNote(note: noteID), as: .user)
        } catch {
            throw .command(error)
        }
        let batch = Capture(
            id: UUID(), transcript: CaptureTools.noteText(details.note), createdAt: clock.now, noteID: noteID)
        try await save(batch)
        return try await makeProposals(for: batch)
    }

    /// All Captures of the user's words, newest first (Task generations from Notes are left out).
    public func captures() async throws(CaptureError) -> [Capture] {
        try await allCaptures().filter { $0.noteID == nil }
    }

    /// The Task generations from this Note, newest first.
    public func taskProposals(forNote noteID: Note.ID) async throws(CaptureError) -> [Capture] {
        try await allCaptures().filter { $0.noteID == noteID }
    }

    private func allCaptures() async throws(CaptureError) -> [Capture] {
        do {
            return try await store.load().sorted { $0.createdAt > $1.createdAt }
        } catch {
            throw .storageFailed(error.localizedDescription)
        }
    }

    // MARK: - Steps

    /// Runs the Proposal's command as the user (changes from Proposals are the user's decisions).
    private func apply(_ command: ProposedCommand) async throws(CommandError) -> CreatedItem {
        switch command {
        case .createTask(let command):
            let task = try await commands.execute(command, as: .user)
            return .task(id: task.id, key: task.key)
        case .createEvent(let command):
            let event = try await commands.execute(command, as: .user)
            return .event(ref: event.ref, title: event.title)
        case .createNote(let command):
            let note = try await commands.execute(command, as: .user)
            return .note(id: note.id, title: note.title)
        case .setTaskDeadline(let command):
            let task = try await commands.execute(command, as: .user)
            return .taskDeadline(id: task.id, key: task.key)
        case .setTaskPlannedDate(let command):
            let task = try await commands.execute(command, as: .user)
            return .taskPlannedDate(id: task.id, key: task.key)
        case .createProject(let command):
            let project = try await commands.execute(command, as: .user)
            return .project(id: project.id, key: project.key)
        }
    }

    private func makeProposals(for original: Capture) async throws(CaptureError) -> Capture {
        let projects: [Project]
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
        } catch {
            throw .command(error)
        }
        if let noteID = original.noteID {
            return try await makeNoteTaskProposals(for: original, note: noteID, projects: projects)
        }
        let allowsNewProject = CaptureTools.asksForNewProject(original.transcript)
        let request = ProposalRequest(
            modelID: preferences.load().llmModelID,
            instructions: CaptureTools.instructions(
                projects: projects, now: clock.now, timeZone: clock.timeZone, allowsNewProject: allowsNewProject),
            transcript: original.transcript,
            tools: CaptureTools.tools(projects: projects, allowsNewProject: allowsNewProject)
        )
        var capture = original
        do {
            let calls = try await llm.propose(request)
            let reading = CaptureTools.read(
                calls, projects: projects, taskKeys: await currentTaskKeys(for: calls),
                allowsNewProject: allowsNewProject, timeZone: clock.timeZone)
            capture = try await self.capture(original.id)
            capture.proposals.removeAll { $0.state == .pending }
            capture.proposals += reading.proposals
            capture.rejectedCalls = reading.rejectedCalls
            capture.status = .processed
            try await save(capture)
            return capture
        } catch let error as CaptureError {
            throw error
        } catch {
            let reason = error.localizedDescription
            capture.status = .failed(reason: reason)
            try await save(capture)
            throw .proposalsFailed(reason)
        }
    }

    /// Asks for Tasks only; they link back to the Note and get its Project unless the LLM chose another.
    /// The Note's Project is looked up now, so a Note moved since the first try gives its new Project.
    private func makeNoteTaskProposals(
        for original: Capture, note noteID: Note.ID, projects: [Project]
    ) async throws(CaptureError) -> Capture {
        let noteProject: Project?
        do {
            noteProject = try await commands.execute(GetNote(note: noteID), as: .user).project
        } catch {
            throw .command(error)
        }
        let request = ProposalRequest(
            modelID: preferences.load().llmModelID,
            instructions: CaptureTools.noteInstructions(
                project: noteProject, projects: projects, now: clock.now, timeZone: clock.timeZone),
            transcript: original.transcript,
            tools: CaptureTools.noteTools(projects: projects)
        )
        do {
            let calls = try await llm.propose(request)
            let reading = CaptureTools.readNoteTasks(
                calls, note: noteID, noteProjectKey: noteProject?.key, projects: projects,
                timeZone: clock.timeZone)
            return try await record(reading, on: original.id)
        } catch let error as CaptureError {
            throw error
        } catch {
            throw try await recordFailure(error, on: original)
        }
    }

    /// Replaces the pending Proposals with the new ones; decided Proposals stay.
    private func record(
        _ reading: CaptureTools.Reading, on captureID: Capture.ID
    ) async throws(CaptureError) -> Capture {
        var capture = try await self.capture(captureID)
        capture.proposals.removeAll { $0.state == .pending }
        capture.proposals += reading.proposals
        capture.rejectedCalls = reading.rejectedCalls
        capture.status = .processed
        try await save(capture)
        return capture
    }

    /// Keeps the Capture as failed and returns the error to throw.
    private func recordFailure(_ error: any Error, on original: Capture) async throws(CaptureError) -> CaptureError {
        let reason = error.localizedDescription
        var capture = original
        capture.status = .failed(reason: reason)
        try await save(capture)
        return .proposalsFailed(reason)
    }

    /// The current Task key of every Task the calls refer to by key, alias or id (unknown ones left out).
    private func currentTaskKeys(for calls: [LLMToolCall]) async -> [String: TaskKey] {
        var keys: [String: TaskKey] = [:]
        for reference in CaptureTools.taskReferences(in: calls) {
            if let task = try? await commands.execute(GetTask(task: reference), as: .user).task {
                keys[reference] = task.key
            }
        }
        return keys
    }

    private func capture(_ id: Capture.ID) async throws(CaptureError) -> Capture {
        guard let found = try await allCaptures().first(where: { $0.id == id }) else { throw .captureNotFound }
        return found
    }

    private func pendingProposal(_ id: Proposal.ID, in captureID: Capture.ID) async throws(CaptureError) -> Proposal {
        guard let proposal = try await capture(captureID).proposal(id) else { throw .proposalNotFound }
        guard proposal.state == .pending else { throw .alreadyDecided(proposal.state) }
        return proposal
    }

    private func update(
        _ proposalID: Proposal.ID, in captureID: Capture.ID, _ change: (inout Proposal) -> Void
    ) async throws(CaptureError) -> Capture {
        var updated = try await capture(captureID)
        guard let index = updated.proposals.firstIndex(where: { $0.id == proposalID }) else {
            throw .proposalNotFound
        }
        change(&updated.proposals[index])
        try await save(updated)
        return updated
    }

    private func save(_ capture: Capture) async throws(CaptureError) {
        do {
            try await store.save(capture)
        } catch {
            throw .storageFailed(error.localizedDescription)
        }
    }
}
