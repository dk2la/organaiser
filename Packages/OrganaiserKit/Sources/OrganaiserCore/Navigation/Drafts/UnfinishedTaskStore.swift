import Foundation

/// What the new-Task dialog held when it was left by clicking away, to show it again when the dialog opens. Unlike a
/// draft nobody saved it, so it stays on this device.
public struct UnfinishedTask: Hashable, Codable, Sendable {
    public var task: NewTask
    /// The draft the dialog was opened from; nil for a new Task.
    public var draft: TaskDraft.ID?

    public init(_ task: NewTask, draft: TaskDraft.ID? = nil) {
        self.task = task
        self.draft = draft
    }

    /// Whether there is any text. Properties alone are not worth keeping.
    var isEmpty: Bool { TaskDraftContent(task: task).isEmpty }
}

/// Where this device keeps the unfinished Task. It does not sync.
public protocol UnfinishedTaskStore: Sendable {
    func load() -> UnfinishedTask?
    /// Replaces what is kept; nil or one without text removes it.
    func save(_ task: UnfinishedTask?)
}

/// An `UnfinishedTaskStore` kept in memory, for tests and previews.
public final class InMemoryUnfinishedTaskStore: UnfinishedTaskStore, @unchecked Sendable {
    private let lock = NSLock()
    private var task: UnfinishedTask?

    public init() {}

    public func load() -> UnfinishedTask? { lock.withLock { task } }

    public func save(_ task: UnfinishedTask?) {
        lock.withLock { self.task = task?.isEmpty == false ? task : nil }
    }
}

/// Keeps the unfinished Task in `UserDefaults` on this device.
public struct UserDefaultsUnfinishedTaskStore: UnfinishedTaskStore, @unchecked Sendable {
    private static let key = "unfinishedTask"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> UnfinishedTask? {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(UnfinishedTask.self, from: $0) }
    }

    public func save(_ task: UnfinishedTask?) {
        let kept = task.flatMap { $0.isEmpty ? nil : $0 }
        defaults.set(kept.flatMap { try? JSONEncoder().encode($0) }, forKey: Self.key)
    }
}
