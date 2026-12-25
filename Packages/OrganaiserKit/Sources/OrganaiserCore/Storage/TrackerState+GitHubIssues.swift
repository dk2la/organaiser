import Foundation

/// The issues on GitHub that Tasks follow, and the Projects that take new ones.
extension TrackerState {
    /// The issue that a Task follows; nil for a Task that was made here.
    func issue(of task: Task.ID) -> GitHubIssueLink? {
        gitHubIssues.values.first { $0.taskID == task }
    }

    /// The Projects whose Tasks the issues of repositories become, the one that switched it on first at the front: of
    /// those for one repository it counts (see `source(of:id:)`). Only two devices at the same moment can switch it on
    /// for two.
    var issueSources: [GitHubIssueSource] {
        gitHubTargets.flatMap { target in
            target.connections.compactMap { connection in
                connection.issuesSince.map { since in
                    GitHubIssueSource(
                        repository: target.name, gitHubID: connection.gitHubID, projectID: connection.projectID,
                        since: since, includesOlder: connection.includesOlderIssues ?? false)
                }
            }
        }.sorted { ($0.since, $0.projectID.uuidString) < ($1.since, $1.projectID.uuidString) }
    }
}

extension [GitHubIssueSource] {
    /// Where the issues of the repository go that GitHub has under this name and id; nil when nobody wants them.
    func source(of name: GitHubRepository, id: Int) -> GitHubIssueSource? {
        first { $0.repository.identity == name.identity && ($0.gitHubID == nil || $0.gitHubID == id) }
    }
}

/// A repository whose issues become Tasks of a Project.
struct GitHubIssueSource: Hashable, Sendable {
    /// The name it is read under.
    let repository: GitHubRepository
    /// See `ConnectedRepository.gitHubID`.
    let gitHubID: Int?
    let projectID: Project.ID
    /// Issues made from then on become Tasks.
    let since: Date
    /// Whether older ones do too while they are open.
    let includesOlder: Bool

    func wants(_ issue: GitHubIssue) -> Bool {
        issue.createdAt >= since || includesOlder && issue.state == .open
    }
}
