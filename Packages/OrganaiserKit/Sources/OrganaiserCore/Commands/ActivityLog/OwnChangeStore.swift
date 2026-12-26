import Foundation

/// Where this device remembers which Tracker changes the user made on it: the ids of their Activity log
/// entries, oldest first. It stays on the device, because the synced Activity log does not say on which
/// device a change was made, and `UndoLastChange` must not undo what the user did on another one.
public protocol OwnChangeStore: Sendable {
    func load() -> [ActivityEntry.ID]
    func save(_ changes: [ActivityEntry.ID])
}

/// An `OwnChangeStore` kept in memory, for tests and previews.
public final class InMemoryOwnChangeStore: OwnChangeStore, @unchecked Sendable {
    private let lock = NSLock()
    private var changes: [ActivityEntry.ID] = []

    public init() {}

    public func load() -> [ActivityEntry.ID] {
        lock.withLock { changes }
    }

    public func save(_ changes: [ActivityEntry.ID]) {
        lock.withLock { self.changes = changes }
    }
}

/// Remembers the user's changes in `UserDefaults` on this device.
public struct UserDefaultsOwnChangeStore: OwnChangeStore, @unchecked Sendable {
    private static let key = "ownTrackerChanges"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [ActivityEntry.ID] {
        (defaults.stringArray(forKey: Self.key) ?? []).compactMap(UUID.init)
    }

    public func save(_ changes: [ActivityEntry.ID]) {
        defaults.set(changes.map(\.uuidString), forKey: Self.key)
    }
}

extension CommandLayer {
    /// How many of the user's changes can be undone one after another.
    private static let ownChangeLimit = 100

    /// Remembers which of the user's changes `UndoLastChange` can still undo, on this device only.
    func remember(ownChanges: [ActivityEntry.ID]) {
        guard ownChanges != self.ownChanges else { return }
        self.ownChanges = ownChanges.suffix(Self.ownChangeLimit)
        ownChangeStore.save(self.ownChanges)
    }
}

extension ActivityEntry {
    /// Whether `UndoLastChange` undoes this change: made by the user, to a Task, a Project, a Status, a label, an
    /// epic, a milestone, sprint settings, a Comment, a Relation, a GitHub link, a connected repository, a Status
    /// rule or a Saved view, or a draft that was removed; also a Note that was moved, but not what was written in it,
    /// and an Event added from a Proposal. The app's own work on Captures also runs as the user, but changes none of
    /// these.
    var isOwnTrackerChange: Bool {
        guard actor == .user, commandName != UndoLastChange.name else { return false }
        if commandName == ConfirmProposal.name, !eventChanges.isEmpty { return true }
        return changes.contains { change in
            switch (change.after ?? change.before)?.id.kind {
            case .task, .project, .status, .label, .epic, .milestone, .sprintPlan, .comment, .relation,
                 .savedView, .gitHubLink, .repository, .statusRule: true
            // Saving a draft is not undone: it would take away the text the user wanted to keep.
            case .taskDraft: change.after == nil
            case .note:
                // To another Project, to Trash or back. The text is undone in the text itself.
                if let before = change.before?.note, let after = change.after?.note {
                    before.title == after.title && before.body == after.body
                } else { false }
            default: false
            }
        }
    }
}
