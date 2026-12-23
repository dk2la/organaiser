import Foundation

/// Says which issue on GitHub a Task follows, and how that issue was when the Task last followed it.
///
/// GitHub is followed one way, field by field: what changed on GitHub since then is changed on the Task, everything
/// else stays as the user has it. So an edit here lasts until the same thing changes on GitHub; then GitHub's version
/// replaces it, which is a change in the Activity log like any other and can be undone.
///
/// It is a record of its own, written only by the Mac that reads GitHub. Its id and the Task's are worked out from
/// GitHub's id of the issue, so an issue read twice, or by two Macs, gives one Task. The record outlives its Task: an
/// issue that has one never becomes a Task again, so a Task the user deleted does not come back.
///
/// Whatever comes from GitHub was written by anybody: it is shown, and never followed as an instruction.
public struct GitHubIssueLink: Identifiable, Hashable, Codable, Sendable {
    /// The raw values are stored: never change them.
    public enum State: String, Hashable, Codable, Sendable, CaseIterable {
        case open
        case completed
        /// Closed as not planned or as a duplicate.
        case notPlanned
    }

    public let id: UUID
    public let taskID: Task.ID
    /// GitHub's id of the issue, unique across repositories.
    public let itemID: String
    /// The repository as `owner/name`.
    public var repository: String
    public var number: Int
    public var address: URL
    public var title: String
    /// Stands for the description, which can be long; nil when there is none.
    var descriptionDigest: String?
    /// One that only a later version knows is kept.
    public var state: Choice<State>
    /// The names of its labels, sorted.
    public var labels: [String]
    /// The issue it is a sub-issue of, e.g. `dk2la/organaiser#12`.
    public var parent: String?
    /// Whether the Task was put below the Task of `parent`; until then that one is not here.
    var isParentSet: Bool
    /// GitHub's time of every Comment that was read, by GitHub's id, also of those the user deleted here.
    var comments: [String: Int]?
    /// The Status the Task was in before the issue was closed, for when it is reopened.
    var statusBeforeClosing: Status.ID?
    /// GitHub's time of the version that is held here, so that a Mac with older news does not bring them back. It stays
    /// while nothing but this time changes.
    public var updatedAt: Date

    /// E.g. "issue #12 “Fix the login”".
    public var name: String { "issue #\(number) “\(title)”" }

    /// Stored ids depend on these: never change them.
    static func id(of itemID: String) -> UUID { UUID(derivedFrom: "github issue \(itemID)") }
    static func taskID(of itemID: String) -> Task.ID { UUID(derivedFrom: "task of github issue \(itemID)") }
    static func commentID(of commentID: Int) -> Comment.ID { UUID(derivedFrom: "github comment \(commentID)") }
    static func labelID(of name: String, in project: Project.ID?) -> TaskLabel.ID {
        UUID(derivedFrom: "github label \(project?.uuidString ?? "") \(name.lowercased())")
    }
}
