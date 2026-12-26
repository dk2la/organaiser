import Foundation

/// The Activity log in memory, with what is asked of it all the time. It keeps that up to date as entries arrive, so
/// that a search while the user types does not go through the whole log.
struct ActivityLog: Sendable {
    /// Oldest first. Entries of the same moment are ordered by id: every device then tells the same story, whatever it
    /// loaded or received first.
    private(set) var entries: [ActivityEntry] = []
    /// When each Task was last changed by a command. Moving it in the Manual order says nothing about the Task, so it
    /// does not count.
    private(set) var lastChanges: [Task.ID: Date] = [:]

    init(_ entries: [ActivityEntry] = []) {
        self.entries = entries
        sort()
        // From the end, so that only the last change of each Task is looked at closely.
        for entry in self.entries.reversed() { note(entry) }
    }

    /// Adds what this device just did, as the last entry.
    mutating func append(_ entry: ActivityEntry) {
        entries.append(entry)
        note(entry)
    }

    /// Puts entries, also earlier ones, in their places. One that is here already is replaced.
    mutating func insert(_ new: [ActivityEntry]) {
        let ids = Set(new.map(\.id))
        if entries.contains(where: { ids.contains($0.id) }) { for entry in new { remove(entry.id) } }
        entries += new
        sort()
        for entry in new { note(entry) }
    }

    mutating func remove(_ id: ActivityEntry.ID) {
        // From the end: mostly it is the one that a stretch of writing goes on with.
        guard let index = entries.lastIndex(where: { $0.id == id }) else { return }
        let removed = entries.remove(at: index)
        let tasks = Set(removed.marks.compactMap { $0.kind == .task && !$0.isRemoved ? $0.id : nil })
            .filter { lastChanges[$0] == removed.time }
        guard !tasks.isEmpty else { return }
        for task in tasks { lastChanges[task] = nil }
        for entry in entries.reversed() { note(entry, only: tasks) }
    }

    private mutating func sort() {
        entries.sort { $0.time != $1.time ? $0.time < $1.time : $0.id.uuidString < $1.id.uuidString }
    }

    private mutating func note(_ entry: ActivityEntry, only tasks: Set<Task.ID>? = nil) {
        for mark in entry.marks where mark.kind == .task && !mark.isRemoved && !mark.facts.contains(.reordered) {
            guard let task = mark.id, tasks?.contains(task) ?? true else { continue }
            if let known = lastChanges[task], known >= entry.time { continue }
            lastChanges[task] = entry.time
        }
    }
}

extension ActivityLog: Equatable {
    /// The rest follows from the entries.
    static func == (lhs: ActivityLog, rhs: ActivityLog) -> Bool { lhs.entries == rhs.entries }
}
