import Foundation

/// The issues on GitHub that Tasks follow, and the Projects that take new ones.
extension TrackerState {
    /// The issue that a Task follows; nil for a Task that was made here.
    func issue(of task: Task.ID) -> GitHubIssueLink? {
        gitHubIssues.values.first { $0.taskID == task }
    }

    /// The Project whose Tasks the issues of a repository become: the one that switched it on first. Only two devices
    /// at the same moment can switch it on for two.
    var issueSources: [GitHubIssueSource] {
        let byRepository = Dictionary(grouping: connectedRepositories(of: nil).filter { $0.issuesSince != nil }) {
            $0.gitHubRepository?.identity
        }
        return byRepository.values.compactMap { repositories in
            let first = repositories.min {
                ($0.issuesSince ?? .distantFuture, $0.id.uuidString)
                    < ($1.issuesSince ?? .distantFuture, $1.id.uuidString)
            }
            guard let first, let name = first.gitHubRepository, let since = first.issuesSince else { return nil }
            return GitHubIssueSource(
                repository: name, projectID: first.projectID, since: since,
                includesOlder: first.includesOlderIssues ?? false)
        }
    }
}

/// A repository whose issues become Tasks of a Project.
struct GitHubIssueSource: Hashable, Sendable {
    let repository: GitHubRepository
    let projectID: Project.ID
    /// Issues made from then on become Tasks.
    let since: Date
    /// Whether older ones do too while they are open.
    let includesOlder: Bool

    func wants(_ issue: GitHubIssue) -> Bool {
        issue.createdAt >= since || includesOlder && issue.state == .open
    }
}
