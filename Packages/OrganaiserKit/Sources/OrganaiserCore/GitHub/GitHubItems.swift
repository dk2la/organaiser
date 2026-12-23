import Foundation

/// A repository on GitHub, e.g. `dk2la/organaiser`.
public struct GitHubRepository: Hashable, Codable, Sendable, CustomStringConvertible {
    public var owner: String
    public var name: String

    public init(owner: String, name: String) {
        self.owner = owner
        self.name = name
    }

    public var description: String { "\(owner)/\(name)" }
}

/// A pull request as GitHub has it now.
public struct GitHubPullRequest: Hashable, Sendable, Identifiable {
    public enum State: Hashable, Sendable {
        case open
        /// Closed without merging.
        case closed
        case merged
    }

    /// GitHub's id, unique across repositories.
    public var id: Int
    public var number: Int
    public var title: String
    /// Markdown; empty when there is none.
    public var body: String
    public var address: URL
    /// The branch the changes are on.
    public var branch: String
    public var targetBranch: String
    public var state: State
    public var isDraft: Bool
    /// Whether a review by a person or team is requested and not yet given.
    public var isReviewRequested: Bool
    /// Whether it can be merged. Nil in lists: only a single pull request has it.
    public var mergeState: GitHubMergeState?
    public var createdAt: Date
    public var updatedAt: Date
    public var mergedAt: Date?

    public init(
        id: Int, number: Int, title: String, body: String = "", address: URL,
        branch: String, targetBranch: String, state: State = .open, isDraft: Bool = false,
        isReviewRequested: Bool = false, mergeState: GitHubMergeState? = nil,
        createdAt: Date, updatedAt: Date, mergedAt: Date? = nil
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.body = body
        self.address = address
        self.branch = branch
        self.targetBranch = targetBranch
        self.state = state
        self.isDraft = isDraft
        self.isReviewRequested = isReviewRequested
        self.mergeState = mergeState
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.mergedAt = mergedAt
    }
}

/// GitHub's `mergeable_state` of a pull request.
public enum GitHubMergeState: String, Hashable, Sendable {
    /// Mergeable, and its checks pass.
    case clean
    /// As `clean`, on a server with pre-receive hooks.
    case hasHooks = "has_hooks"
    /// Mergeable, but a check fails or is running.
    case unstable
    /// The branch must be updated first.
    case behind
    /// Something required is missing, such as a review.
    case blocked
    /// There are merge conflicts.
    case dirty
    case draft
    /// Not known yet (GitHub works it out after the first request), or a state added later.
    case unknown

    /// Ready for merge as Linear means it: mergeable with every check passing.
    public var isReadyForMerge: Bool { self == .clean || self == .hasHooks }
}

/// A commit on a branch.
public struct GitHubCommit: Hashable, Sendable, Identifiable {
    public var sha: String
    public var message: String
    public var address: URL
    /// When it was committed, which can be long before it was pushed.
    public var committedAt: Date

    public var id: String { sha }

    public init(sha: String, message: String, address: URL, committedAt: Date) {
        self.sha = sha
        self.message = message
        self.address = address
        self.committedAt = committedAt
    }
}

/// An issue as GitHub has it now. Never a pull request, although GitHub lists those as issues too.
public struct GitHubIssue: Hashable, Sendable, Identifiable {
    public enum State: Hashable, Sendable {
        case open
        /// Closed as completed, or without a reason.
        case completed
        /// Closed as not planned or as a duplicate.
        case notPlanned
    }

    /// GitHub's id, unique across repositories.
    public var id: Int
    public var number: Int
    public var title: String
    /// Markdown; empty when there is none.
    public var body: String
    public var address: URL
    public var state: State
    public var labels: [GitHubLabel]
    /// How many sub-issues it has; `GitHubClient.subIssues` reads them.
    public var subIssueCount: Int
    /// How many comments it has; `GitHubClient.comments` reads them.
    public var commentCount: Int
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: Int, number: Int, title: String, body: String = "", address: URL, state: State = .open,
        labels: [GitHubLabel] = [], subIssueCount: Int = 0, commentCount: Int = 0,
        createdAt: Date, updatedAt: Date
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.body = body
        self.address = address
        self.state = state
        self.labels = labels
        self.subIssueCount = subIssueCount
        self.commentCount = commentCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// A label of an issue.
public struct GitHubLabel: Hashable, Sendable {
    public var name: String
    /// Six hexadecimal digits without `#`, if known.
    public var color: String?

    public init(name: String, color: String? = nil) {
        self.name = name
        self.color = color
    }
}

/// A comment on an issue.
public struct GitHubComment: Hashable, Sendable, Identifiable {
    public var id: Int
    /// Markdown.
    public var body: String
    /// The author's login; nil when the account is gone.
    public var author: String?
    public var address: URL
    public var createdAt: Date
    public var updatedAt: Date

    public init(id: Int, body: String, author: String?, address: URL, createdAt: Date, updatedAt: Date) {
        self.id = id
        self.body = body
        self.author = author
        self.address = address
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
