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

    /// Reads `owner/name` or an address of the repository, e.g. `https://github.com/owner/name/pulls`; nil when it is
    /// neither.
    public init?(_ text: String) {
        var text = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        for start in ["https://", "http://", "ssh://", "git@", "www."] where text.lowercased().hasPrefix(start) {
            text = text.dropFirst(start.count)
        }
        let isAddress = ["github.com/", "github.com:"].contains { text.lowercased().hasPrefix($0) }
        if isAddress { text = text.dropFirst("github.com/".count) }
        let parts = text.prefix { $0 != "?" && $0 != "#" }.split(separator: "/")
        guard parts.count == 2 || isAddress && parts.count > 2 else { return nil }
        let name = parts[1].hasSuffix(".git") ? parts[1].dropLast(4) : parts[1]
        guard parts[0].wholeMatch(of: /[A-Za-z0-9](?:[A-Za-z0-9_-]{0,98})/) != nil,
              name.wholeMatch(of: /[A-Za-z0-9._-]{1,100}/) != nil, name != ".", name != ".." else { return nil }
        self.init(owner: String(parts[0]), name: String(name))
    }

    /// The same for every spelling: GitHub ignores the case of both parts.
    var identity: String { description.lowercased() }
}

/// What someone is to the repository they wrote in.
public enum GitHubAuthorAssociation: Hashable, Sendable {
    case owner
    case member
    case collaborator
    /// Anyone else: in a public repository everybody can open pull requests and issues.
    case other

    /// Reads GitHub's `author_association`. Anything unknown is `other`.
    init(_ name: String?) {
        self = switch name {
        case "OWNER": .owner
        case "MEMBER": .member
        case "COLLABORATOR": .collaborator
        default: .other
        }
    }

    /// Whether what they write may change a Task.
    public var isCollaborator: Bool { self != .other }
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
    /// When it was closed or merged; nil while it is open.
    public var closedAt: Date?
    public var authorAssociation: GitHubAuthorAssociation
    /// Whether a person opened it from a branch of the repository itself, which only those who may push there can.
    public var isFromOwnBranch: Bool

    /// Whether what it says may change a Task: nobody from outside opened it. GitHub calls some members of a private
    /// organization mere contributors, but their branch tells. An app may push too, yet it can repeat what outsiders
    /// wrote, such as the release notes of a dependency.
    public var isByCollaborator: Bool { authorAssociation.isCollaborator || isFromOwnBranch }

    public init(
        id: Int, number: Int, title: String, body: String = "", address: URL,
        branch: String, targetBranch: String, state: State = .open, isDraft: Bool = false,
        isReviewRequested: Bool = false, mergeState: GitHubMergeState? = nil,
        createdAt: Date, updatedAt: Date, mergedAt: Date? = nil, closedAt: Date? = nil,
        authorAssociation: GitHubAuthorAssociation = .other, isFromOwnBranch: Bool = false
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
        self.closedAt = closedAt
        self.authorAssociation = authorAssociation
        self.isFromOwnBranch = isFromOwnBranch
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

/// A branch and the commit it is at.
public struct GitHubBranch: Hashable, Sendable {
    public var name: String
    public var sha: String

    public init(name: String, sha: String) {
        self.name = name
        self.sha = sha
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
    /// The issue it is a sub-issue of, which can be in another repository.
    public var parent: GitHubIssuePlace?
    /// How many sub-issues it has; `GitHubClient.subIssues` reads them.
    public var subIssueCount: Int
    /// How many comments it has; `GitHubClient.comments` reads them.
    public var commentCount: Int
    public var createdAt: Date
    /// GitHub leaves it as it was when only the parent of the issue changes.
    public var updatedAt: Date
    /// When it was closed; nil while it is open.
    public var closedAt: Date?
    public var authorAssociation: GitHubAuthorAssociation

    public init(
        id: Int, number: Int, title: String, body: String = "", address: URL, state: State = .open,
        labels: [GitHubLabel] = [], parent: GitHubIssuePlace? = nil, subIssueCount: Int = 0, commentCount: Int = 0,
        createdAt: Date, updatedAt: Date, closedAt: Date? = nil,
        authorAssociation: GitHubAuthorAssociation = .other
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.body = body
        self.address = address
        self.state = state
        self.labels = labels
        self.parent = parent
        self.subIssueCount = subIssueCount
        self.commentCount = commentCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.closedAt = closedAt
        self.authorAssociation = authorAssociation
    }
}

/// Where an issue is: its repository and number.
public struct GitHubIssuePlace: Hashable, Sendable, CustomStringConvertible {
    public var repository: GitHubRepository
    public var number: Int

    public init(_ repository: GitHubRepository, number: Int) {
        self.repository = repository
        self.number = number
    }

    /// Reads the address of an issue, on github.com or in GitHub's API; nil when it is neither.
    init?(_ address: URL) {
        var parts = address.pathComponents.filter { $0 != "/" }
        switch address.host()?.lowercased() {
        case "github.com": break
        case "api.github.com" where parts.first == "repos": parts.removeFirst()
        default: return nil
        }
        guard parts.count == 4, parts[2] == "issues", let number = Int(parts[3]),
              let repository = GitHubRepository("\(parts[0])/\(parts[1])") else { return nil }
        self.init(repository, number: number)
    }

    /// E.g. `dk2la/organaiser#12`.
    public var description: String { "\(repository)#\(number)" }

    /// The same for every spelling.
    var identity: String { "\(repository.identity)#\(number)" }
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
