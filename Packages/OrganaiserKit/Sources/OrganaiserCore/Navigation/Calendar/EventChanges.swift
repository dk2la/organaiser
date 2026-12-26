import Foundation
import Observation

/// Changes Events for the user, one change after the other. For an occurrence of a recurring Event it asks first which
/// occurrences the change is for, once per change. It remembers its changes to take them back.
@MainActor
@Observable
public final class EventChanges {
    /// What to change of an Event; what is nil stays as it is.
    struct Edit: Hashable, Sendable {
        var title: String?
        var calendarID: String?
        var start: Date?
        var end: Date?
        var isAllDay: Bool?
        /// Empty for none.
        var notes: String?
        var recurrence: Recurrence?
        /// False when it no longer repeats.
        var repeats: Bool?

        var changesRecurrence: Bool { recurrence != nil || repeats != nil }

        /// Both changes as one; the later one counts where they differ.
        func followed(by later: Edit) -> Edit {
            Edit(
                title: later.title ?? title, calendarID: later.calendarID ?? calendarID, start: later.start ?? start,
                end: later.end ?? end, isAllDay: later.isAllDay ?? isAllDay, notes: later.notes ?? notes,
                recurrence: later.repeats == false ? nil : later.recurrence ?? recurrence,
                repeats: later.recurrence != nil ? nil : later.repeats ?? repeats)
        }
    }

    enum Change: Hashable, Sendable {
        case edit(Edit)
        /// To another start, as long as it is.
        case move(Date)
        case delete
    }

    /// Which occurrences of a recurring Event is a change for?
    public struct Question: Identifiable, Sendable {
        public let id = UUID()
        public let event: Event
        let change: Change

        public var title: String {
            switch change {
            case .edit: "Save changes to “\(event.shownTitle)”?"
            case .move: "Move “\(event.shownTitle)”?"
            case .delete: "Delete “\(event.shownTitle)”?"
            }
        }

        public var isDeletion: Bool { change == .delete }

        /// False for a change to how the Event repeats, which is for all future occurrences.
        public var allowsThisOccurrence: Bool {
            if case .edit(let edit) = change { !edit.changesRecurrence } else { true }
        }
    }

    public private(set) var question: Question?
    /// Why the last change failed.
    public private(set) var errorMessage: String?

    private let commands: CommandLayer
    /// Gets each changed Event as it was and as it is now; nil when it is deleted.
    @ObservationIgnored var onChange: @MainActor (_ before: Event, _ after: Event?) async -> Void = { _, _ in }
    /// Runs when a change did not happen: the user cancelled it, or it failed.
    @ObservationIgnored var onRefusal: @MainActor (Event) -> Void = { _ in }
    @ObservationIgnored private var last: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var running = 0
    /// What became of the Events that got a new identity through a change, such as a part of a series.
    @ObservationIgnored private var successors: [EventRef: EventRef] = [:]
    /// What `⌘Z` takes back. The window sets its own, which also knows the Events that quick entry created.
    @ObservationIgnored public var history = EventHistory()

    init(commands: CommandLayer) {
        self.commands = commands
    }

    /// Whether a change is being made now.
    var isChanging: Bool { running > 0 }

    // MARK: Changing

    func change(_ event: Event, _ change: Change) {
        guard event.isRecurring else { return enqueue(change, of: event, span: .thisOccurrence) }
        // The first change is still being asked about: one answer is enough for both.
        if let question, question.event.ref == event.ref, case .edit(let first) = question.change,
           case .edit(let second) = change {
            self.question = Question(event: event, change: .edit(first.followed(by: second)))
        } else {
            question = Question(event: event, change: change)
        }
    }

    /// Makes the change the user was asked about.
    /// - Parameter question: the one that was answered, for a dialog that has closed before it says so.
    public func answer(_ span: RecurrenceSpan, to question: Question? = nil) {
        guard let question = question ?? self.question else { return }
        self.question = nil
        enqueue(question.change, of: question.event, span: span)
    }

    /// Leaves the Event as it is.
    public func cancel() {
        guard let question else { return }
        self.question = nil
        onRefusal(question.event)
    }

    /// Creates an Event; nil when that failed.
    func create(_ command: CreateEvent) async -> Event? {
        do {
            let event = try await commands.execute(command, as: .user)
            errorMessage = nil
            await rememberLastChange()
            return event
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    private func enqueue(_ change: Change, of event: Event, span: RecurrenceSpan) {
        let last = last
        running += 1
        self.last = _Concurrency.Task {
            await last?.value
            await make(change, of: event, span: span)
        }
    }

    private func make(_ change: Change, of asked: Event, span: RecurrenceSpan) async {
        var event = asked
        event.ref = current(asked.ref)
        do {
            let changed = try await execute(change, on: event.ref, span: span)
            if let changed, changed.ref != event.ref { successors[event.ref] = changed.ref }
            errorMessage = nil
            await rememberLastChange()
            running -= 1
            await onChange(event, changed)
        } catch {
            running -= 1
            errorMessage = error.localizedDescription
            onRefusal(event)
        }
    }

    private func execute(
        _ change: Change, on event: EventRef, span: RecurrenceSpan
    ) async throws(CommandError) -> Event? {
        switch change {
        case .edit(let edit):
            return try await commands.execute(
                UpdateEvent(
                    event: event, calendarID: edit.calendarID, title: edit.title, start: edit.start, end: edit.end,
                    isAllDay: edit.isAllDay, notes: edit.notes, span: span, recurrence: edit.recurrence,
                    repeats: edit.repeats),
                as: .user)
        case .move(let start):
            return try await commands.execute(MoveEvent(event: event, start: start, span: span), as: .user)
        case .delete:
            try await commands.execute(DeleteEvent(event: event, span: span), as: .user)
            return nil
        }
    }

    private func current(_ ref: EventRef) -> EventRef {
        var ref = ref
        while let next = successors[ref], next != ref { ref = next }
        return ref
    }

    /// Waits until every change is made and shown.
    func settle() async { await last?.value }

    // MARK: Taking back

    private func rememberLastChange() async {
        let log = try? await commands.execute(ListActivityLog(actor: .user), as: .user)
        if let entry = log?.first, !entry.eventChanges.isEmpty { history.remember(entry.id) }
    }

    /// Takes back this change, or the last one, and returns what happened, for the user to read.
    func undo(_ entry: ActivityEntry.ID? = nil) async -> String {
        await settle()
        guard let entryID = history.take(entry) else { return "There is no change to an Event to undo." }
        do {
            let log = try await commands.execute(ListActivityLog(actor: .user), as: .user)
            let summary = log.first { $0.id == entryID }?.eventChanges.first?.summary
            try await commands.execute(UndoChange(entryID: entryID), as: .user)
            errorMessage = nil
            return summary.map { "Undone: \($0)" } ?? "Undone"
        } catch {
            return error.localizedDescription
        }
    }
}

/// The changes of Events that the user made in one window, as their entries of the Activity log.
@MainActor
public final class EventHistory {
    /// Oldest first.
    private var entries: [ActivityEntry.ID] = []

    public init() {}

    var last: ActivityEntry.ID? { entries.last }

    func remember(_ entry: ActivityEntry.ID) {
        if entry != entries.last { entries.append(entry) }
    }

    /// Takes out this entry, or the last one; nil when it is not there, or no more.
    func take(_ entry: ActivityEntry.ID? = nil) -> ActivityEntry.ID? {
        guard let entry else { return entries.popLast() }
        return entries.lastIndex(of: entry).map { entries.remove(at: $0) }
    }
}

extension Event {
    /// The title, or what an Event without one is called.
    public var shownTitle: String { title.trimmed.isEmpty ? Self.untitled : title }

    /// The title of an Event made without typing one.
    static let untitled = "New event"
}
