import Foundation

/// A repository on GitHub that a Project is connected to: a Mac with a GitHub token reads its pull requests, and
/// its issues when that is switched on.
///
/// It is a record of its own, so two devices can each connect one. Its id is worked out from the Project and the
/// repository, so the same one connected twice is one record.
public struct ConnectedRepository: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let projectID: Project.ID
    /// The repository as `owner/name`, in the spelling the user gave.
    public let repository: String
    /// GitHub's id of the repository, from the first time it was read; nil until then. The name can go to somebody
    /// else's repository one day, which must not take the place of this one.
    public var gitHubID: Int?
    /// When it was connected. What happened on GitHub before is linked, but is no news.
    public var connectedAt: Date
    /// When it was switched on that new issues become Tasks of the Project (see `GitHubIssueLink`); nil while that is
    /// off.
    public var issuesSince: Date?
    /// Whether issues from before that become Tasks too while they are open; nil means no.
    public var includesOlderIssues: Bool?
    /// Since when its commits are linked too; nil while they are not.
    public var commitsSince: Date?

    public init(_ repository: GitHubRepository, to project: Project.ID, at date: Date) {
        id = Self.id(of: repository, in: project)
        projectID = project
        self.repository = repository.description
        connectedAt = date
    }

    /// The repository to read; nil when the record holds no valid name.
    public var gitHubRepository: GitHubRepository? { GitHubRepository(repository) }

    /// Stored ids depend on this: never change it.
    static func id(of repository: GitHubRepository, in project: Project.ID) -> UUID {
        UUID(derivedFrom: [UUID(derivedFrom: "repository \(repository.identity)"), project])
    }
}
