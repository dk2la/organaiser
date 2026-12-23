import Foundation

extension GitHubLinker {
    /// Notes which pull requests are ready for merge.
    mutating func note(_ work: GitHubWork) {
        for link in Array(state.gitHubLinks.values) {
            if let isReady = work.isReady[link.itemID] { note(isReady: isReady, for: link, at: work.readAt) }
        }
    }

    /// Links the commits. Call it after all pull requests were linked. Returns whether that was all.
    mutating func link(_ commits: [GitHubCommitReading]) -> Bool {
        for reading in commits {
            guard changed < RefreshGitHub.mostChanges else { return false }
            link(reading)
        }
        return true
    }

    /// Adds a new link. What happened before the repository was connected, or before the Task existed, moves no Task.
    mutating func add(_ link: GitHubLink) {
        var link = link
        let created = state.tasks[link.taskID]?.createdAt ?? .distantPast
        if link.newsDate < max(created, connectedAt[link.repository.lowercased()] ?? .distantPast) {
            link.markApplied()
        }
        state.gitHubLinks[link.id] = link
        changed += 1
    }

    /// Notes the news that no Status rule makes anything of, so that they are not looked at again. Call it once
    /// everything is linked: what a Task has to do depends on all its links.
    mutating func settleNewsWithoutEffect() {
        for transition in GitHubTransitions(state).all() where transition.move == nil {
            state.markApplied(transition)
            hasSettled = true
        }
    }

    private mutating func note(isReady: Bool, for link: GitHubLink, at date: Date) {
        var updated = link
        if isReady, [.open, .reviewRequested].contains(link.state.known) {
            updated.state = Choice(.readyForMerge)
            updated.readyForMergeAt = date
        } else if !isReady, link.state.known == .readyForMerge {
            // Back to what it was before; the list does not say so.
            let isReviewRequested = link.reviewRequestedAt.map { $0 >= link.openedAt ?? .distantPast } ?? false
            updated.state = Choice(isReviewRequested ? .reviewRequested : .open)
        }
        guard updated != link else { return }
        state.gitHubLinks[link.id] = updated
        changed += 1
    }

    private mutating func link(_ reading: GitHubCommitReading) {
        for (task, mention) in mentionedTasks(reading.mentions).sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            guard let mention = GitHubLink.Mention(mention.kind) else { continue }
            let new = GitHubLink(reading, task: task, mention: mention)
            guard !state.isRemoved(new) else { continue }
            // A pull request of the Task that brought the commit says it all.
            let isTold = reading.pullRequests?.contains { pullRequest in
                let id = GitHubLink.id(of: .pullRequest, itemID: pullRequest.itemID, task: task)
                return state.gitHubLinks[id].map { !state.isRemoved($0) } ?? false
            } ?? false
            guard var known = state.gitHubLinks[new.id] else {
                if isTold { continue }
                add(new)
                continue
            }
            guard new.state.known == .merged, known.state.known != .merged else { continue }
            known.state = new.state
            known.mergedAt = new.mergedAt
            known.isByCollaborator = new.isByCollaborator
            if isTold { known.markApplied() }
            state.gitHubLinks[new.id] = known
            changed += 1
        }
    }
}

extension GitHubLink {
    /// The commit as it was found, linked to `task` for the first time.
    fileprivate init(_ reading: GitHubCommitReading, task: Task.ID, mention: Mention) {
        let commit = reading.commit
        self.init(
            id: Self.id(of: .commit, itemID: commit.sha, task: task), taskID: task, kind: .commit,
            itemID: commit.sha, repository: reading.repository.description, title: reading.title,
            address: commit.address, mention: mention,
            // Only a collaborator can push. What came with a pull request was written by whoever opened that.
            isByCollaborator: reading.pullRequests?.allSatisfy(\.isByCollaborator) ?? false,
            state: reading.isOnDefaultBranch ? .merged : .open, updatedAt: commit.committedAt)
        openedAt = reading.pushedAt
        if reading.isOnDefaultBranch {
            let merged = reading.pullRequests?.compactMap(\.mergedAt).min()
            mergedAt = merged ?? reading.reachedDefaultAt ?? reading.pushedAt
        }
    }
}
