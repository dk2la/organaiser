import Foundation

/// What the user has typed on the page of one Task and not sent yet. Leaving the page never sends a Comment, so
/// the text is kept on this device until it is sent or given up.
public struct CommentDrafts: Hashable, Codable, Sendable {
    /// The new Comment.
    public var new: String
    /// The Comments that are being edited, with their texts.
    public var edits: [Comment.ID: String]
    /// The new Checklist item and the new subtask, when the user left the app in the middle of them. Texts kept by an
    /// earlier version have neither.
    public var newItem: String?
    public var newSubtask: String?

    public init(new: String = "", edits: [Comment.ID: String] = [:]) {
        self.new = new
        self.edits = edits
    }

    var isEmpty: Bool {
        new.allSatisfy(\.isWhitespace) && edits.isEmpty && newItem == nil && newSubtask == nil
    }
}

/// Where this device keeps the unsent Comments. They do not sync.
public protocol CommentDraftStore: Sendable {
    func load(of task: Task.ID) -> CommentDrafts
    /// Replaces what is kept for the Task; empty ones remove it.
    func save(_ drafts: CommentDrafts, of task: Task.ID)
}

/// A `CommentDraftStore` kept in memory, for tests and previews.
public final class InMemoryCommentDraftStore: CommentDraftStore, @unchecked Sendable {
    private let lock = NSLock()
    private var drafts: [Task.ID: CommentDrafts] = [:]

    public init() {}

    public func load(of task: Task.ID) -> CommentDrafts { lock.withLock { drafts[task] } ?? CommentDrafts() }

    public func save(_ drafts: CommentDrafts, of task: Task.ID) {
        lock.withLock { self.drafts[task] = drafts.isEmpty ? nil : drafts }
    }
}

/// Keeps the unsent Comments in `UserDefaults` on this device.
public struct UserDefaultsCommentDraftStore: CommentDraftStore, @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load(of task: Task.ID) -> CommentDrafts {
        defaults.data(forKey: Self.key(task)).flatMap { try? JSONDecoder().decode(CommentDrafts.self, from: $0) }
            ?? CommentDrafts()
    }

    public func save(_ drafts: CommentDrafts, of task: Task.ID) {
        defaults.set(drafts.isEmpty ? nil : try? JSONEncoder().encode(drafts), forKey: Self.key(task))
    }

    private static func key(_ task: Task.ID) -> String { "commentDrafts.\(task.uuidString)" }
}
