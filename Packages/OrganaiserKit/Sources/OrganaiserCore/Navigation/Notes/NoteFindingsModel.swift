import Foundation
import Observation

/// The Tasks and Events found in a Note ("Find Tasks and Events"), listed under it, without any UI. Each is a Proposal
/// until the user adds it; nothing is created before. They are kept with the Note, on every device. A Capture that
/// names no Note can also have proposed a Note or a Project.
@MainActor
@Observable
public final class NoteFindingsModel {
    /// One item under the Note.
    public struct Row: Identifiable, Hashable, Sendable {
        /// The id of the Proposal, or of a Task that has none here.
        public let id: UUID
        public let type: ProposalType
        public let title: String
        /// What adding it creates or created; nil for a Task that was not proposed here.
        public let command: ProposedCommand?
        /// What became of it; nil until it is added.
        public let item: CreatedItem?

        public var isAdded: Bool { item != nil }
    }

    public enum Fix: Hashable, Sendable {
        /// The key for the LLM is missing or was refused.
        case openSettings
        case tryAgain
    }

    /// Why nothing was found or added, in one line, and what the user can do about it.
    public struct Problem: Hashable, Sendable {
        public let message: String
        public let fix: Fix?

        /// Whether a step failed because an API key is missing or was refused.
        static func isAboutKey(_ reason: String) -> Bool {
            let problems: [any Error] = [
                CaptureLLMError.missingAPIKey, CaptureLLMError.http(status: 401, message: nil),
                SpeechTranscriberError.missingAPIKey, SpeechTranscriberError.service(kind: "auth_error", message: nil)
            ]
            return problems.contains { $0.localizedDescription == reason }
        }
    }

    /// What came of looking.
    public enum Outcome: Hashable, Sendable {
        case found(Int)
        case nothing
        /// `problem` says why.
        case failed
    }

    public let noteID: Note.ID
    public private(set) var rows: [Row] = []
    public private(set) var isFinding = false
    public private(set) var problem: Problem?
    /// Whether the last search found nothing that is not added already.
    public private(set) var foundNothing = false
    /// What the LLM proposed that is neither a Task nor an Event, or could not be read.
    public private(set) var leftOut: [RejectedToolCall] = []
    /// Whether the keys go to the rows instead of the list of Notes.
    public private(set) var isActive = false

    /// The Project key of the Note.
    public private(set) var projectKey: String?

    /// The row whose fields are open, and what they hold; it is stored with `saveEdit()`.
    public private(set) var editedID: Row.ID?
    public var draft: ProposedCommand?
    /// What the fields can be set to.
    public private(set) var choices = ProposalEditingChoices()

    private var highlight = MenuHighlight<Row.ID>()
    /// Which record each Proposal is in.
    @ObservationIgnored private var batches: [Row.ID: Capture.ID] = [:]
    @ObservationIgnored private var busy: Set<Row.ID> = []
    /// Whether the user has gone on with something else since the search began.
    @ObservationIgnored private var hasMovedOn = false
    @ObservationIgnored private let commands: CommandLayer
    @ObservationIgnored private let service: CaptureService

    public init(commands: CommandLayer, noteID: Note.ID) {
        self.commands = commands
        self.noteID = noteID
        service = CaptureService(commands: commands)
    }

    /// How many are not added yet.
    public var countLeft: Int { rows.count { !$0.isAdded } }

    // MARK: What is there

    /// Shows what is stored now, e.g. after a sync or an undo.
    public func refresh() async {
        let note = try? await commands.execute(GetNote(note: noteID), as: .user)
        projectKey = note?.project?.key
        if let captures = try? await service.proposals(inNote: noteID) { show(captures, tasks: note?.tasks ?? []) }
    }

    /// The latest search takes the place of the ones before, but not of what was added or edited there, nor of what it
    /// does not look for.
    private func show(_ captures: [Capture], tasks: [Task]) {
        // The Tasks in a dictation may be found while cleaning up its text fails.
        let latest = captures.first { $0.status == .processed || $0.isDictation && !$0.proposals.isEmpty }
        leftOut = latest?.rejectedCalls ?? []
        batches = [:]
        var rows: [Row] = []
        var shownTasks: Set<Task.ID> = []
        for capture in captures {
            for proposal in capture.proposals where capture.id == latest?.id || proposal.outlastsSearch {
                guard let row = Self.row(for: proposal, tasks: tasks) else { continue }
                rows.append(row)
                batches[row.id] = capture.id
                if let task = row.item?.itemID { shownTasks.insert(task) }
            }
        }
        rows += tasks.filter { !shownTasks.contains($0.id) }.map {
            Row(id: $0.id, type: .task, title: $0.title, command: nil, item: .task(id: $0.id, key: $0.key))
        }
        self.rows = rows
        if rows.isEmpty { isActive = false }
        if let editedID, !rows.contains(where: { $0.id == editedID && !$0.isAdded }) { cancelEdit() }
    }

    /// nil for one that was dismissed, and for a Task that is gone since.
    private static func row(for proposal: Proposal, tasks: [Task]) -> Row? {
        guard let item = proposal.createdItem else {
            guard proposal.state == .pending else { return nil }
            return Row(
                id: proposal.id, type: proposal.command.type, title: proposal.title, command: proposal.command,
                item: nil)
        }
        var title = proposal.title
        if case .task(let id, _) = item {
            guard let task = tasks.first(where: { $0.id == id }) else { return nil }
            title = task.title
        }
        return Row(id: proposal.id, type: proposal.command.type, title: title, command: proposal.command,
            item: item)
    }

    // MARK: Looking

    /// Looks for Tasks and Events in the stored text of the Note. The keys then go to the rows, unless the user has
    /// moved on meanwhile. Returns nil while it is looking already.
    @discardableResult
    public func find() async -> Outcome? {
        guard !isFinding else { return nil }
        isFinding = true
        defer { isFinding = false }
        hasMovedOn = false
        isActive = false
        problem = nil
        foundNothing = false
        do {
            let found = try await search()
            await refresh()
            let left = found.proposals.count { $0.state == .pending }
            foundNothing = left == 0
            guard left > 0 else { return .nothing }
            if !hasMovedOn { activate() }
            return .found(left)
        } catch {
            problem = Self.problem(of: error)
            await refresh()
            return .failed
        }
    }

    /// A search that failed is done again rather than kept beside the new one, unless the text is another one now. A
    /// dictation is finished first, which looks for them too.
    private func search() async throws(CaptureError) -> Capture {
        let note = try? await commands.execute(GetNote(note: noteID), as: .user).note
        guard let last = try await service.proposals(inNote: noteID).first else {
            return try await service.findTasksAndEvents(inNote: noteID)
        }
        let goesOn = switch last.status {
        case .processed: false
        case .failed: last.isDictation || last.transcript == note.map(CaptureTools.noteText)
        case .queued, .transcriptionFailed, .transcribed: last.isDictation
        }
        if goesOn { return try await service.retry(last.id) }
        return try await service.findTasksAndEvents(inNote: noteID)
    }

    private static func problem(of error: CaptureError) -> Problem {
        guard case .proposalsFailed(let reason) = error else {
            return Problem(message: error.localizedDescription, fix: nil)
        }
        return Problem(message: reason, fix: Problem.isAboutKey(reason) ? .openSettings : .tryAgain)
    }

    // MARK: Moving through the rows

    /// The row Return adds; nil while the keys are for something else.
    public var highlightedID: Row.ID? { isActive ? highlight.id(in: rows.map(\.id)) : nil }

    public func moveHighlight(by step: Int) { highlight.move(by: step, in: rows.map(\.id)) }

    /// The keys go to the rows, from the first one that is not added yet.
    public func activate() {
        guard let first = rows.first(where: { !$0.isAdded }) ?? rows.first else { return }
        highlight.set(first.id)
        isActive = true
    }

    /// The keys go back to the list or the text.
    public func leave() {
        hasMovedOn = true
        isActive = false
    }

    // MARK: Deciding

    /// Creates the Task or the Event; a Task links back to the Note. The next one left is highlighted, and after the
    /// last one the keys go back to the list. Returns whether it is added.
    @discardableResult
    public func add(_ id: Row.ID) async -> Bool {
        if editedID == id, await !saveEdit() { return false }
        let isAdded = await decide(id) { service, batch throws(CaptureError) in
            try await service.confirm(id, in: batch)
        }
        if isAdded { highlightNextLeft() }
        return isAdded
    }

    /// Adds all that are left, one by one, so that one that fails does not keep back the others. Returns whether none
    /// is left.
    @discardableResult
    public func addAll() async -> Bool {
        var failure: Problem?
        for row in rows where !row.isAdded {
            if await !add(row.id) { failure = problem ?? failure }
        }
        problem = failure
        return countLeft == 0
    }

    private func highlightNextLeft() {
        if let next = rows.first(where: { !$0.isAdded }) { highlight.set(next.id) } else { isActive = false }
    }

    /// Drops one that is not added; the row after it is highlighted.
    public func dismiss(_ id: Row.ID) async {
        let place = rows.firstIndex { $0.id == id } ?? 0
        let isDropped = await decide(id) { service, batch throws(CaptureError) in
            try await service.discard(id, in: batch)
        }
        if isDropped, !rows.isEmpty { highlight.set(rows[min(place, rows.count - 1)].id) }
    }

    /// Replaces what adding it creates. Returns whether it is stored.
    @discardableResult
    public func edit(_ id: Row.ID, to command: ProposedCommand) async -> Bool {
        await decide(id) { service, batch throws(CaptureError) in try await service.edit(id, in: batch, to: command) }
    }

    // MARK: Editing a row in place

    /// Opens the fields of a row that is not added yet. The keys go to the rows.
    public func startEditing(_ id: Row.ID) {
        guard let row = rows.first(where: { $0.id == id }), !row.isAdded, let command = row.command else { return }
        (editedID, draft, problem) = (id, command, nil)
        highlight.set(id)
        isActive = true
        _Concurrency.Task { await loadChoices() }
    }

    public func loadChoices() async { choices = await service.editingChoices() }

    /// What the edited row can be: a Task or an Event, and a Note or a Project if it was proposed as one.
    public var draftTypes: [ProposalType] {
        guard let draft, let row = rows.first(where: { $0.id == editedID }) else { return [] }
        let others = draft.otherTypes.filter { $0 != .note || ![.task, .event].contains(row.type) }
        return ProposalType.allCases.filter { $0 == draft.type || others.contains($0) }
    }

    /// Makes a Task of an Event, an Event of a Task, or either of a Note. What both have stays; a Task gets the Project
    /// of the Note.
    public func changeDraft(to type: ProposalType, now: Date = .now, timeZone: TimeZone = .current) {
        let today = Day(containing: now, in: timeZone)
        guard draft?.type != type, var changed = draft?.changingType(to: type, today: today, timeZone: timeZone) else {
            return
        }
        if case .createTask(var task) = changed, task.projectKey == nil {
            task.projectKey = projectKey
            changed = .createTask(task)
        }
        draft = changed
    }

    /// Stores what the fields hold and closes them. False when that failed: they stay open then, and `problem` says
    /// why.
    @discardableResult
    public func saveEdit() async -> Bool {
        guard let id = editedID, let draft else { return true }
        guard !draft.title.trimmed.isEmpty else {
            problem = Problem(message: "\(draft.type.nameWithArticle.capitalizedFirstLetter) needs a title.", fix: nil)
            return false
        }
        if draft != rows.first(where: { $0.id == id })?.command {
            guard await edit(id, to: draft) else { return false }
        }
        if editedID == id { cancelEdit() }
        return true
    }

    /// Closes the fields; the row stays as it was.
    public func cancelEdit() { (editedID, draft) = (nil, nil) }

    // MARK: What was added

    /// The Event a row was added as; nil when it is no longer in the calendars. One that was moved since is looked for
    /// further away.
    public func event(of row: Row) async -> Event? {
        guard case .event(let ref, _)? = row.item, case .createEvent(let command)? = row.command else { return nil }
        for days in [1.0, 365.0] {
            let range = days * 24 * 3600
            let events = try? await commands.execute(
                ListEvents(
                    start: command.start.addingTimeInterval(-range), end: command.start.addingTimeInterval(range)),
                as: .user)
            if let event = events?.first(where: { $0.ref.eventID == ref.eventID }) { return event }
        }
        return nil
    }

    @discardableResult
    private func decide(
        _ id: Row.ID, _ step: (CaptureService, Capture.ID) async throws(CaptureError) -> Capture
    ) async -> Bool {
        guard rows.contains(where: { $0.id == id && !$0.isAdded }), let batch = batches[id],
              busy.insert(id).inserted else { return false }
        defer { busy.remove(id) }
        do {
            _ = try await step(service, batch)
            problem = nil
            await refresh()
            return true
        } catch {
            problem = Problem(message: error.localizedDescription, fix: nil)
            await refresh()
            return false
        }
    }
}

private extension Proposal {
    var outlastsSearch: Bool { state != .pending || isEdited || ![.task, .event].contains(command.type) }
}
