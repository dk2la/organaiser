import Foundation

// GitHub's answer formats: only the fields Organaiser reads.

/// An item of a list, with the date the list is cut off by.
protocol GitHubListItem: Decodable, Identifiable {
    var date: Date { get }
}

struct RepositoryAnswer: Decodable {
    let id: Int
}

struct PullRequestAnswer: GitHubListItem {
    struct Branch: Decodable {
        let ref: String
        /// nil when it was deleted.
        let repo: RepositoryAnswer?
    }

    struct User: Decodable {
        let type: String?
    }

    /// A requested person or team; only that there is one matters.
    struct Reviewer: Decodable {}

    let id: Int
    let number: Int
    let title: String
    let body: String?
    let htmlUrl: URL
    let state: String
    let draft: Bool?
    let head: Branch
    let base: Branch
    let user: User?
    let requestedReviewers: [Reviewer]?
    let requestedTeams: [Reviewer]?
    /// Only a single pull request has it.
    let mergeableState: String?
    let createdAt: Date
    let updatedAt: Date
    let mergedAt: Date?
    let closedAt: Date?
    let authorAssociation: String?

    enum CodingKeys: String, CodingKey {
        case id, number, title, body, state, draft, head, base, user
        case htmlUrl = "html_url"
        case requestedReviewers = "requested_reviewers"
        case requestedTeams = "requested_teams"
        case mergeableState = "mergeable_state"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case mergedAt = "merged_at"
        case closedAt = "closed_at"
        case authorAssociation = "author_association"
    }

    var date: Date { updatedAt }

    var pullRequest: GitHubPullRequest {
        GitHubPullRequest(
            id: id, number: number, title: title, body: body ?? "", address: htmlUrl,
            branch: head.ref, targetBranch: base.ref,
            state: mergedAt != nil ? .merged : state == "open" ? .open : .closed, isDraft: draft ?? false,
            isReviewRequested: requestedReviewers?.isEmpty == false || requestedTeams?.isEmpty == false,
            mergeState: mergeableState.map { GitHubMergeState(rawValue: $0) ?? .unknown },
            createdAt: createdAt, updatedAt: updatedAt, mergedAt: mergedAt, closedAt: closedAt,
            authorAssociation: GitHubAuthorAssociation(authorAssociation),
            isFromOwnBranch: user?.type == "User" && head.repo != nil && head.repo?.id == base.repo?.id)
    }
}

struct CommitAnswer: GitHubListItem {
    struct Commit: Decodable {
        let message: String
        let author: Person?
        let committer: Person?
    }

    struct Person: Decodable {
        let date: Date?
    }

    let sha: String
    let htmlUrl: URL
    let commit: Commit

    enum CodingKeys: String, CodingKey {
        case sha, commit
        case htmlUrl = "html_url"
    }

    var id: String { sha }
    var date: Date { commit.committer?.date ?? commit.author?.date ?? .distantPast }

    var gitHubCommit: GitHubCommit {
        GitHubCommit(sha: sha, message: commit.message, address: htmlUrl, committedAt: date)
    }
}

struct BranchAnswer: GitHubListItem {
    struct Commit: Decodable {
        let sha: String
    }

    let name: String
    let commit: Commit

    enum CodingKeys: String, CodingKey {
        case name, commit
    }

    var id: String { name }
    /// GitHub gives none, and the list is never cut off by it.
    var date: Date { .distantPast }

    var branch: GitHubBranch { GitHubBranch(name: name, sha: commit.sha) }
}

/// GitHub gives a label as an object or only as its name.
struct LabelAnswer: Decodable {
    let name: String?
    let color: String?

    enum CodingKeys: String, CodingKey {
        case name, color
    }

    init(from decoder: any Decoder) throws {
        if let name = try? decoder.singleValueContainer().decode(String.self) {
            self.name = name
            color = nil
        } else {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            name = try fields.decodeIfPresent(String.self, forKey: .name)
            color = try fields.decodeIfPresent(String.self, forKey: .color)
        }
    }
}

struct IssueAnswer: GitHubListItem {
    struct SubIssues: Decodable {
        let total: Int
    }

    struct PullRequest: Decodable {}

    let id: Int
    let number: Int
    let title: String
    let body: String?
    let htmlUrl: URL
    let state: String
    let stateReason: String?
    let labels: [LabelAnswer]
    let comments: Int?
    let subIssuesSummary: SubIssues?
    let pullRequest: PullRequest?
    /// Left out for an issue without a parent.
    let parentIssueUrl: URL?
    let createdAt: Date
    let updatedAt: Date
    let closedAt: Date?
    let authorAssociation: String?

    enum CodingKeys: String, CodingKey {
        case id, number, title, body, state, labels, comments
        case htmlUrl = "html_url"
        case stateReason = "state_reason"
        case subIssuesSummary = "sub_issues_summary"
        case pullRequest = "pull_request"
        case parentIssueUrl = "parent_issue_url"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case closedAt = "closed_at"
        case authorAssociation = "author_association"
    }

    var date: Date { updatedAt }
    /// GitHub lists pull requests as issues too.
    var isPullRequest: Bool { pullRequest != nil }

    var issue: GitHubIssue {
        GitHubIssue(
            id: id, number: number, title: title, body: body ?? "", address: htmlUrl, state: issueState,
            labels: labels.compactMap { label in label.name.map { GitHubLabel(name: $0, color: label.color) } },
            parent: parentIssueUrl.flatMap(GitHubIssuePlace.init), subIssueCount: subIssuesSummary?.total ?? 0,
            commentCount: comments ?? 0, createdAt: createdAt, updatedAt: updatedAt, closedAt: closedAt,
            authorAssociation: GitHubAuthorAssociation(authorAssociation))
    }

    private var issueState: GitHubIssue.State {
        guard state != "open" else { return .open }
        return ["not_planned", "duplicate"].contains(stateReason) ? .notPlanned : .completed
    }
}

struct CommentAnswer: GitHubListItem {
    struct User: Decodable {
        let login: String
    }

    let id: Int
    let body: String?
    let user: User?
    let htmlUrl: URL
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, body, user
        case htmlUrl = "html_url"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    var date: Date { updatedAt }

    var comment: GitHubComment {
        GitHubComment(
            id: id, body: body ?? "", author: user?.login, address: htmlUrl,
            createdAt: createdAt, updatedAt: updatedAt)
    }
}
