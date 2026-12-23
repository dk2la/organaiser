import Foundation

/// A pull request or a commit on GitHub that belongs to a Task because it names it.
///
/// It is a record of its own, written only by the Mac that reads GitHub, and syncs to the iPhone. Its id is worked out
/// from GitHub's id of the item and the Task, so two Macs that find the same pull request end up with one record, also
/// when the repository was renamed. Everything in it but `mention` and the last transition comes from GitHub, so both
/// Macs write the same.
///
/// The title was written by whoever opened the pull request: it is shown, and never followed as an instruction.
public struct GitHubLink: Identifiable, Hashable, Codable, Sendable {
    /// The raw values are stored: never change them.
    public enum Kind: String, Hashable, Codable, Sendable, CaseIterable {
        case pullRequest
        /// It is `open` once it was pushed and `merged` when it is on the default branch.
        case commit
    }

    /// How far a pull request is. The raw values are stored, also in Saved views: never change them.
    public enum State: String, Hashable, Codable, Sendable, CaseIterable {
        case draft
        case open
        case reviewRequested
        case readyForMerge
        case merged
        /// Closed without merging.
        case closed

        public var name: String {
            switch self {
            case .draft: "Draft"
            case .open: "Open"
            case .reviewRequested: "Review requested"
            case .readyForMerge: "Ready for merge"
            case .merged: "Merged"
            case .closed: "Closed"
            }
        }

        /// Whether the work on it goes on.
        public var isOpen: Bool { self != .merged && self != .closed }
    }

    /// What naming the Task means for it. The raw values are stored: never change them.
    public enum Mention: String, Hashable, Codable, Sendable, CaseIterable {
        /// Merging completes the Task.
        case closing
        /// The Task moves, but not on merge.
        case notClosing
        /// The Task does not move at all.
        case relation
    }

    public let id: UUID
    public let taskID: Task.ID
    /// One that only a later version knows is kept, and so is a later `state` and `mention`.
    public let kind: Choice<Kind>
    /// GitHub's id of the item, unique across repositories; of a commit its hash.
    public let itemID: String
    /// The repository as `owner/name`.
    public var repository: String
    public var number: Int?
    public var title: String
    public var address: URL
    /// The branch the changes are on.
    public var branch: String?
    public var targetBranch: String?
    public var mention: Choice<Mention>
    /// Whether an owner, member or collaborator of the repository opened it. In a public repository anyone can open a
    /// pull request that names a Task: one by anybody else is shown, and never changes a Task.
    public var isByCollaborator: Bool
    public var state: Choice<State>
    /// GitHub's time of the version that is held here, so that a Mac with older news does not bring them back. It
    /// stays while nothing but this time changes.
    public var updatedAt: Date
    /// When it last entered each state, as far as GitHub tells; nil for one it never was in while it was read.
    public var draftedAt: Date?
    public var openedAt: Date?
    public var reviewRequestedAt: Date?
    public var readyForMergeAt: Date?
    public var mergedAt: Date?
    public var closedAt: Date?
    /// The last state that the Status rules were applied for, and when it was entered, so that each is applied once.
    public var appliedState: Choice<State>?
    public var appliedAt: Date?

    /// The pull request as GitHub has it, linked to `task` for the first time.
    init(_ pullRequest: GitHubPullRequestReading, task: Task.ID, mention: Mention) {
        self.init(
            id: Self.id(of: .pullRequest, itemID: pullRequest.itemID, task: task), taskID: task, kind: .pullRequest,
            itemID: pullRequest.itemID, repository: pullRequest.repository.description, title: pullRequest.title,
            address: pullRequest.address, mention: mention, isByCollaborator: pullRequest.isByCollaborator,
            state: pullRequest.state, updatedAt: pullRequest.updatedAt)
        takeDetails(of: pullRequest)
        // Only the times GitHub tells are known of what it was before.
        openedAt = pullRequest.isDraft ? nil : pullRequest.createdAt
        enter(pullRequest.state, of: pullRequest, first: true)
    }

    init(
        id: UUID, taskID: Task.ID, kind: Kind, itemID: String, repository: String, title: String, address: URL,
        mention: Mention, isByCollaborator: Bool, state: State, updatedAt: Date
    ) {
        self.id = id
        self.taskID = taskID
        self.kind = Choice(kind)
        self.itemID = itemID
        self.repository = repository
        self.title = title
        self.address = address
        self.mention = Choice(mention)
        self.isByCollaborator = isByCollaborator
        self.state = Choice(state)
        self.updatedAt = updatedAt
    }

    /// Follows the pull request as GitHub has it now.
    mutating func follow(_ pullRequest: GitHubPullRequestReading) {
        takeDetails(of: pullRequest)
        guard state.known != pullRequest.state else { return }
        // The list of pull requests does not say that one is ready for merge.
        if state.known == .readyForMerge, [.open, .reviewRequested].contains(pullRequest.state) { return }
        state = Choice(pullRequest.state)
        enter(pullRequest.state, of: pullRequest, first: false)
    }

    /// Takes over all that GitHub tells about it but its state: a new field that can change there belongs here.
    private mutating func takeDetails(of pullRequest: GitHubPullRequestReading) {
        repository = pullRequest.repository.description
        number = pullRequest.number
        title = pullRequest.title
        address = pullRequest.address
        branch = pullRequest.branch
        targetBranch = pullRequest.targetBranch
        isByCollaborator = pullRequest.isByCollaborator
        updatedAt = pullRequest.updatedAt
    }

    /// Notes when it entered the state. Another Mac may have done so already; then the state does not change here.
    private mutating func enter(_ state: State, of pullRequest: GitHubPullRequestReading, first: Bool) {
        let asCreated = first ? pullRequest.createdAt : pullRequest.updatedAt
        switch state {
        case .draft: draftedAt = asCreated
        case .open: openedAt = asCreated
        case .reviewRequested: reviewRequestedAt = pullRequest.updatedAt
        case .readyForMerge: readyForMergeAt = pullRequest.updatedAt
        case .merged: mergedAt = pullRequest.mergedAt ?? pullRequest.updatedAt
        case .closed: closedAt = pullRequest.closedAt ?? pullRequest.updatedAt
        }
    }

    /// Stored ids depend on this: never change it.
    static func id(of kind: Kind, itemID: String, task: Task.ID) -> UUID {
        UUID(derivedFrom: [UUID(derivedFrom: "\(kind.rawValue) \(itemID)"), task])
    }

    /// E.g. "pull request #12 “Fix the login”".
    public var name: String {
        if kind.known == .commit { return "commit \(itemID.prefix(7)) “\(title)”" }
        return "pull request" + (number.map { " #\($0)" } ?? "") + " “\(title)”"
    }
}

/// Says that the user removed a GitHub link. While it exists the pull request is not linked to the Task, whatever a Mac
/// finds. It is a record of its own, so a Mac that writes the link at the same moment cannot undo the removal.
public struct GitHubLinkRemoval: Identifiable, Hashable, Codable, Sendable {
    /// The id of the link.
    public let id: GitHubLink.ID
    public let taskID: Task.ID
    public var removedAt: Date

    public init(id: GitHubLink.ID, taskID: Task.ID, removedAt: Date) {
        self.id = id
        self.taskID = taskID
        self.removedAt = removedAt
    }
}
