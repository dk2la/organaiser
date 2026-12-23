import Foundation

/// Links to pull requests and the repositories they come from.
extension TrackerState {
    /// The links of a Task that the user has not removed: what is still open first, then the latest first.
    func links(of task: Task.ID) -> [GitHubLink] {
        gitHubLinks.values.filter { $0.taskID == task && !isRemoved($0) }.sorted { lhs, rhs in
            let isOpen = (lhs.state.known?.isOpen ?? true, rhs.state.known?.isOpen ?? true)
            guard isOpen.0 == isOpen.1 else { return isOpen.0 }
            let created = (lhs.draftedAt ?? lhs.openedAt ?? .distantPast, rhs.draftedAt ?? rhs.openedAt ?? .distantPast)
            return created.0 == created.1 ? lhs.id.uuidString < rhs.id.uuidString : created.0 > created.1
        }
    }

    /// A Mac may have written the link again before it knew.
    func isRemoved(_ link: GitHubLink) -> Bool { gitHubLinkRemovals[link.id] != nil }

    /// The repositories of a Project by name; for nil those of every Project that is not in Trash.
    func connectedRepositories(of project: Project.ID?) -> [ConnectedRepository] {
        repositories.values.filter { repository in
            projects[repository.projectID]?.isInTrash == false && (project == nil || repository.projectID == project)
        }.sorted {
            ($0.repository.lowercased(), $0.id.uuidString) < ($1.repository.lowercased(), $1.id.uuidString)
        }
    }

    /// The links whose Task is not here: it has not synced yet, or was deleted on another device.
    var orphanedLinks: Set<GitHubLink.ID> {
        Set(gitHubLinks.values.filter { tasks[$0.taskID] == nil }.map(\.id))
    }

    /// After an undo: a link it took away was removed by the user like any other, so it does not come back.
    mutating func keepUndoneLinksRemoved(since earlier: TrackerState, at now: Date) {
        for link in earlier.gitHubLinks.values
        where gitHubLinks[link.id] == nil && !isRemoved(link) && tasks[link.taskID] != nil {
            gitHubLinkRemovals[link.id] = GitHubLinkRemoval(id: link.id, taskID: link.taskID, removedAt: now)
        }
    }
}
