import Foundation

/// What news about its pull requests and commits means for a Task.
struct GitHubTransition: Hashable, Sendable {
    struct Move: Hashable, Sendable {
        let status: Status.ID
        /// The id of the Activity log entry of the move. Every Mac works out the same one, so a transition that two
        /// Macs apply at the same moment is one entry.
        let entryID: UUID
    }

    let task: Task.ID
    /// The links with news. Once this transition was applied they have none any more.
    let links: [GitHubLink.ID]
    /// nil when the news change nothing.
    let move: Move?
}

/// Finds the Tasks whose pull requests or commits reached a state that no Status rule was applied for yet.
///
/// - Several pull requests: the one that is behind the others decides, so the Task moves when the last one gets there.
///   One that was closed without merging no longer counts. Merging moves the Task only if a link completes it: the one
///   merged last, or one that was merged while that one was open.
/// - Commits follow the rules for every branch: `opened` when they are pushed, `merged` when they reach the default
///   branch and no linked pull request is open. A commit elsewhere holds nothing up, because after a squash it never
///   gets there.
/// - What was old when it was linked is no news (see `GitHubLinker.add`).
/// - News about a Task in Trash wait until it is restored.
/// - A Task marked as a duplicate stays one, and a Status the user or an Agent chose later than GitHub stays
///   too. A merge that completes the Task gives way only to somebody who closed or reopened it after that, not to a
///   move between open Statuses.
struct GitHubTransitions {
    private struct Event {
        let kind: StatusRuleEvent
        /// The link whose news it is.
        let cause: GitHubLink
        /// The link whose target branch counts.
        let target: GitHubLink
    }

    private let state: TrackerState
    private let linksWithEffect: [Task.ID: [GitHubLink]]

    init(_ state: TrackerState) {
        self.state = state
        let connected = Set(state.connectedRepositories(of: nil).map { $0.repository.lowercased() })
        linksWithEffect = Dictionary(grouping: state.gitHubLinks.values.filter { link in
            // Anyone can open a pull request in a public repository. Only a collaborator's changes a Task.
            link.isByCollaborator && link.kind.known != nil && link.state.known != nil
                && [.closing, .notClosing].contains(link.mention.known)
                && connected.contains(link.repository.lowercased()) && !state.isRemoved(link)
        }, by: \.taskID)
    }

    /// All that are due.
    func all() -> [GitHubTransition] {
        linksWithEffect.keys.sorted { $0.uuidString < $1.uuidString }.compactMap(transition(of:))
    }

    /// nil without news.
    func transition(of id: Task.ID) -> GitHubTransition? {
        guard let task = state.tasks[id], !task.isInTrash, let links = linksWithEffect[id] else { return nil }
        let news = links.filter(isNews)
        guard !news.isEmpty else { return nil }
        let event = pullRequestEvent(of: task, among: links, news: news)
            ?? commitEvent(among: links, news: news)
        return GitHubTransition(task: id, links: news.map(\.id), move: event.flatMap { move(task, after: $0) })
    }

    // MARK: News

    /// The state that the rules were applied for last. For one only a later version knows it is the present one.
    private func appliedState(of link: GitHubLink) -> GitHubLink.State? {
        link.appliedState.flatMap { $0.known ?? link.state.known }
    }

    private func isNews(_ link: GitHubLink) -> Bool {
        let applied = appliedState(of: link)
        guard applied != link.state.known else { return false }
        // Its checks run again after every push. That is no step back, and it is not ready for a second time then.
        return !(applied == .readyForMerge && [.open, .reviewRequested].contains(link.state.known))
    }

    // MARK: Events

    private func pullRequestEvent(of task: Task, among links: [GitHubLink], news: [GitHubLink]) -> Event? {
        let pullRequests = links.filter { $0.kind.known == .pullRequest }
        let active = pullRequests.filter { $0.state.known != .closed }
        guard let state = active.compactMap(\.state.known).min() else { return nil }
        let there = active.filter { $0.state.known == state }
        let applied = pullRequests.compactMap(appliedState).filter { $0 != .closed }
        let arrived = news.filter { link in
            guard link.kind.known == .pullRequest, link.state.known == state else { return false }
            // A review that was given is no new pull request.
            return !(state == .open && appliedState(of: link) == .reviewRequested)
        }
        // Closing the one that held up the merged ones lets the Task move.
        let gaveWay = state != .merged ? [] : news.filter { link in
            link.kind.known == .pullRequest && link.state.known == .closed && appliedState(of: link)?.isOpen == true
        }
        guard let cause = (arrived.isEmpty ? gaveWay : arrived).latest, let kind = StatusRuleEvent(state),
              let target = arrived.latest ?? there.latest else { return nil }
        let event = Event(kind: kind, cause: cause, target: target)
        if state == .merged { return isCompleting(cause, among: links) ? event : nil }
        // Another pull request brought the Task there already, and the user may have moved it on since.
        let status = status(of: task, after: event)
        let isThere = applied.min() == state && there.contains { link in
            !news.contains(link) && self.status(of: task, after: Event(kind: kind, cause: link, target: link)) == status
        }
        return isThere ? nil : event
    }

    /// Whether the Task is completed now that `last` is out of the way: by itself, or by a pull request or commit
    /// that had to wait for it.
    private func isCompleting(_ last: GitHubLink, among links: [GitHubLink]) -> Bool {
        let start = [last.draftedAt, last.openedAt].compactMap(\.self).min() ?? .distantPast
        return links.contains { link in
            link.mention.known == .closing && link.state.known == .merged
                && (link.id == last.id || link.enteredStateAt >= start)
        }
    }

    private func commitEvent(among links: [GitHubLink], news: [GitHubLink]) -> Event? {
        let commits = news.filter { $0.kind.known == .commit }
        let isPullRequestOpen = links.contains { $0.kind.known == .pullRequest && $0.state.known?.isOpen == true }
        let completing = commits.filter { $0.state.known == .merged && $0.mention.known == .closing }
        if let cause = completing.latest {
            return isPullRequestOpen ? nil : Event(kind: .merged, cause: cause, target: cause)
        }
        guard let cause = commits.latest else { return nil }
        let isUnderWay = links.contains { $0.state.known?.isOpen == true && !news.contains($0) }
        return isUnderWay ? nil : Event(kind: .opened, cause: cause, target: cause)
    }

    // MARK: Moving

    private func status(of task: Task, after event: Event) -> Status? {
        state.status(after: event.kind, on: event.target.targetBranch, in: task.projectID)
    }

    private func move(_ task: Task, after event: Event) -> GitHubTransition.Move? {
        guard let status = status(of: task, after: event), status.id != state.status(of: task)?.id,
              !state.isInDuplicate(task) else { return nil }
        let isCompleted = event.kind == .merged && status.category.isClosed
        guard !isDecided(task, since: event.cause.newsDate, isCompleted: isCompleted) else { return nil }
        let entryID = event.cause.transitionID
        guard !state.activityLog.contains(where: { $0.id == entryID }) else { return nil }
        return GitHubTransition.Move(status: status.id, entryID: entryID)
    }

    /// Whether the user or an Agent gave the Task another Status after `date`. When a merge completes the Task, only
    /// closing or reopening it counts.
    private func isDecided(_ task: Task, since date: Date, isCompleted: Bool) -> Bool {
        for entry in state.activityLog.reversed() {
            guard entry.time > date else { return false }
            if case .automatic = entry.actor { continue }
            guard entry.touches(.task, task.id) else { continue }
            // Deleting a Status moves its Tasks, but says nothing about them.
            guard !entry.changes.contains(where: { $0.before?.status != nil && $0.after == nil }) else { continue }
            let isMoved = entry.changes.contains { change in
                guard let before = change.before?.task, let after = change.after?.task else { return false }
                guard after.id == task.id, before.statusID != after.statusID, before.projectID == after.projectID
                else { return false }
                return !isCompleted || isClosed(before) || isClosed(after)
            }
            if isMoved { return true }
        }
        return false
    }

    /// Whether the Status it had is a completed or canceled one.
    private func isClosed(_ task: Task) -> Bool { state.status(of: task)?.category.isClosed == true }
}

private extension [GitHubLink] {
    /// The one that entered its state last.
    var latest: GitHubLink? {
        self.max { ($0.enteredStateAt, $0.id.uuidString) < ($1.enteredStateAt, $1.id.uuidString) }
    }
}

extension GitHubLink.State: Comparable {
    /// How far it is. Compare only what was not closed.
    private var progress: Int {
        switch self {
        case .draft: 0
        case .open: 1
        case .reviewRequested: 2
        case .readyForMerge: 3
        case .merged: 4
        case .closed: 5
        }
    }

    public static func < (lhs: GitHubLink.State, rhs: GitHubLink.State) -> Bool { lhs.progress < rhs.progress }
}

extension GitHubLink {
    /// When it entered its present state.
    var enteredStateAt: Date {
        let date = switch state.known {
        case .draft: draftedAt
        case .open: openedAt
        case .reviewRequested: reviewRequestedAt
        case .readyForMerge: readyForMergeAt
        case .merged: mergedAt
        case .closed: closedAt
        case nil: nil as Date?
        }
        return date ?? updatedAt
    }

    /// When it came to concern its Task. A pull request that was open for long can name a Task only now: before it was
    /// linked its last update stands for that.
    var newsDate: Date {
        let isNew = appliedState == nil && kind.known == .pullRequest && state.known?.isOpen == true
        return isNew ? max(enteredStateAt, updatedAt) : enteredStateAt
    }

    /// Notes that a rule was applied for the present state, or that there was none to apply. The time is that of the
    /// state, not of now, so that every Mac notes the same.
    mutating func markApplied() {
        appliedState = state
        appliedAt = enteredStateAt
    }

    /// The same on every Mac for the present state. A commit enters each state once, but every Mac notices that at
    /// another time, and so it is with a pull request that becomes ready for merge.
    fileprivate var transitionID: UUID {
        var time = enteredStateAt
        if kind.known == .commit { time = .distantPast } else if state.known == .readyForMerge { time = updatedAt }
        let seconds = Int64(time.timeIntervalSince1970.rounded())
        return UUID(derivedFrom: [UUID(derivedFrom: "transition \(state.rawValue) \(seconds)"), id])
    }

    /// Merges what another device stored with what this one has: a transition that was applied here is not forgotten
    /// because the other device did not know that yet.
    func keepingApplied(of local: GitHubLink) -> GitHubLink {
        guard let appliedAt = local.appliedAt, appliedAt > self.appliedAt ?? .distantPast else { return self }
        var kept = self
        kept.appliedAt = appliedAt
        kept.appliedState = local.appliedState
        return kept
    }
}

extension TrackerState {
    mutating func markApplied(_ transition: GitHubTransition) {
        for id in transition.links { gitHubLinks[id]?.markApplied() }
    }
}
