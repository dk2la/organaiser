import Foundation

/// Makes Tasks follow issues as they were read. Following the same again changes nothing.
///
/// Only what changed on GitHub since the Task last followed it is changed on the Task: compare with `GitHubIssueLink`.
struct GitHubIssueFollower {
    private(set) var created: Set<Task.ID> = []
    private(set) var changed: Set<Task.ID> = []
    private var writtenText = 0
    /// The Tasks this run closed that were open before, and those whose Status GitHub decided.
    private var closed: Set<Task.ID> = []
    private var decided: Set<Task.ID> = []
    /// The issues that got another parent on GitHub just now.
    private var reparented: Set<GitHubIssueLink.ID> = []
    private let sources: [String: GitHubIssueSource]
    private let state: TrackerState

    /// `state` is the data before the run.
    init(_ state: TrackerState) {
        self.state = state
        sources = Dictionary(state.issueSources.map { ($0.repository.identity, $0) }) { first, _ in first }
    }

    /// Whether this run may change more.
    var hasRoom: Bool { changed.count < SyncGitHubIssues.mostTasks && writtenText < SyncGitHubIssues.mostText }

    /// Whether the Comments have to be read before the Task can follow the issue.
    func needsComments(_ reading: GitHubIssueReading) -> Bool {
        guard case .notRead = reading.comments, let source = sources[reading.repository.identity] else { return false }
        guard let link = state.gitHubIssues[GitHubIssueLink.id(of: reading.itemID)] else {
            return reading.issue.commentCount > 0 && source.wants(reading.issue)
        }
        guard link.updatedAt < reading.issue.updatedAt, state.tasks[link.taskID]?.isInTrash == false
        else { return false }
        return reading.issue.commentCount > 0 || link.comments?.isEmpty == false
    }

    mutating func follow(_ reading: GitHubIssueReading, in context: inout CommandContext) {
        // It may have been switched off while GitHub was asked.
        guard let source = sources[reading.repository.identity] else { return }
        guard let link = context.state.gitHubIssues[GitHubIssueLink.id(of: reading.itemID)] else {
            let id = GitHubIssueLink.taskID(of: reading.itemID)
            if context.state.tasks[id] != nil {
                // Another Mac made the Task and could not send the rest: go on from here.
                let comments = comment(reading, on: id, known: nil, in: &context)
                store(GitHubIssueLink(reading), with: comments, in: &context)
            } else if source.wants(reading.issue) {
                create(id, from: reading, in: source.projectID, context: &context)
            }
            return
        }
        // Without its Task, or with it in Trash, nothing is noted: it catches up when the Task is back.
        guard let task = context.state.tasks[link.taskID], !task.isInTrash,
              reading.issue.updatedAt >= link.updatedAt else { return }
        update(task, link: link, from: reading, in: &context)
    }

    // MARK: New Tasks

    private mutating func create(
        _ id: Task.ID, from reading: GitHubIssueReading, in projectID: Project.ID, context: inout CommandContext
    ) {
        let issue = reading.issue
        guard let project = context.state.projects[projectID],
              let status = context.state.statuses(in: issue.state.category ?? .backlog, of: projectID).first
        else { return }
        var task = Task(
            id: id, key: context.state.nextTaskKey(prefix: project.key), title: reading.title, statusID: status.id,
            createdAt: issue.createdAt, projectID: projectID, description: reading.description)
        task.enter(status, at: issue.closedAt ?? issue.updatedAt)
        task.setLabels(Set(issue.labels.map { label($0, forTasksIn: projectID, in: &context) }))
        _ = context.state.add(task)
        created.insert(id)
        changed.insert(id)
        writtenText += reading.description?.utf8.count ?? 0
        let comments = comment(reading, on: id, known: nil, in: &context)
        store(GitHubIssueLink(reading), with: comments, in: &context)
    }

    // MARK: Changes

    private mutating func update(
        _ old: Task, link: GitHubIssueLink, from reading: GitHubIssueReading, in context: inout CommandContext
    ) {
        var task = old
        var new = GitHubIssueLink(reading)
        new.statusBeforeClosing = link.statusBeforeClosing
        new.isParentSet = link.isParentSet
        if new.title != link.title { task.title = new.title }
        if new.descriptionDigest != link.descriptionDigest { task.description = reading.description }
        followLabels(of: &task, from: link, to: reading.issue.labels, in: &context)
        if new.state != link.state { followState(of: &task, from: link, to: &new, reading, in: &context) }
        if new.parent?.lowercased() != link.parent?.lowercased() {
            let earlier = link.isParentSet ? link.parent.flatMap { context.state.taskID(ofIssue: $0) } : nil
            if let earlier, task.parentID == earlier { task.parentID = nil }
            new.isParentSet = false
            reparented.insert(new.id)
        }
        if task != old {
            context.state.tasks[task.id] = task
            changed.insert(task.id)
            writtenText += 2 * max(old.description?.utf8.count ?? 0, task.description?.utf8.count ?? 0)
            if task.statusID != old.statusID { context.state.placeAtTopOfGroup([task.id], now: context.now) }
        }
        new.comments = link.comments
        let comments = comment(reading, on: task.id, known: link.comments, in: &context)
        store(new, with: comments, replacing: link, in: &context)
    }

    /// Stores what the Task follows now, unless only GitHub's time is new: everything on GitHub changes that.
    /// When there was no room for all Comments the time stays behind, so that the next run goes on.
    private mutating func store(
        _ link: GitHubIssueLink, with comments: CommentResult, replacing old: GitHubIssueLink? = nil,
        in context: inout CommandContext
    ) {
        var link = link
        if let known = comments.known { link.comments = known.isEmpty ? nil : known }
        if !comments.isComplete { link.updatedAt = old?.updatedAt ?? link.updatedAt - 1 }
        if let old {
            var comparable = link
            comparable.updatedAt = old.updatedAt
            guard comparable != old else { return }
        }
        changed.insert(link.taskID)
        context.state.gitHubIssues[link.id] = link
    }

    /// A label that was added or removed on GitHub is added or removed here; the user's own ones stay.
    private func followLabels(
        of task: inout Task, from link: GitHubIssueLink, to labels: [GitHubLabel], in context: inout CommandContext
    ) {
        let before = Set(link.labels.map { $0.lowercased() })
        let after = Set(labels.map { $0.name.lowercased() })
        guard before != after else { return }
        let removed = before.subtracting(after).compactMap {
            context.state.label(ofGitHub: $0, forTasksIn: task.projectID)?.id
        }
        var ids = context.state.labelIDs(of: task, without: Set(removed))
        let shown = Set(context.state.labels(of: task).map(\.id))
        for label in labels where !before.contains(label.name.lowercased()) {
            let id = self.label(label, forTasksIn: task.projectID, in: &context)
            if !shown.contains(id) { ids.insert(id) }
        }
        if ids != Set(task.labelIDs ?? []) { task.setLabels(ids) }
    }

    /// The label that stands for one of GitHub's; made when there is none.
    private func label(
        _ label: GitHubLabel, forTasksIn projectID: Project.ID?, in context: inout CommandContext
    ) -> TaskLabel.ID {
        if let known = context.state.label(ofGitHub: label.name, forTasksIn: projectID) { return known.id }
        let new = TaskLabel(
            id: GitHubIssueLink.labelID(of: label.name, in: projectID), name: label.name,
            color: LabelColor(gitHub: label.color), projectID: projectID, createdAt: context.now)
        context.state.labels[new.id] = new
        return new.id
    }

    /// Open or closed follows GitHub; which open or closed Status it is stays with the user.
    private mutating func followState(
        of task: inout Task, from link: GitHubIssueLink, to new: inout GitHubIssueLink, _ reading: GitHubIssueReading,
        in context: inout CommandContext
    ) {
        guard let status = context.state.status(of: task), !context.state.isInDuplicate(task) else { return }
        let choice: StatusChoice
        if let category = reading.issue.state.category {
            // One closed here already stays as the user closed it, unless GitHub now says it was closed otherwise.
            guard !status.category.isClosed || status.category == link.state.known?.issueState.category else { return }
            if !status.category.isClosed {
                new.statusBeforeClosing = status.id
                closed.insert(task.id)
            }
            choice = .category(category)
        } else {
            new.statusBeforeClosing = nil
            guard status.category.isClosed else { return }
            let earlier = context.state.statuses(of: task.projectID).first { $0.id == link.statusBeforeClosing }
            choice = earlier.flatMap { $0.category.isClosed ? nil : .id($0.id) } ?? .category(.backlog)
        }
        guard (try? context.move(&task, to: choice)) != nil else { return }
        decided.insert(task.id)
        if let closedAt = reading.issue.closedAt {
            if task.doneAt != nil { task.doneAt = closedAt }
            if task.canceledAt != nil { task.canceledAt = closedAt }
        }
    }

    // MARK: Comments

    private struct CommentResult {
        /// GitHub's times of the Comments read so far; nil when they are not known.
        var known: [String: Int]?
        var isComplete: Bool
    }

    /// Adds, changes and deletes Comments like on GitHub. One the user deleted here stays deleted.
    private mutating func comment(
        _ reading: GitHubIssueReading, on task: Task.ID, known: [String: Int]?, in context: inout CommandContext
    ) -> CommentResult {
        guard case .read(let comments) = reading.comments else { return CommentResult(known: nil, isComplete: true) }
        var known = known ?? [:]
        for comment in comments {
            let time = Int(comment.updatedAt.timeIntervalSince1970)
            let earlier = known[String(comment.id)]
            guard earlier.map({ $0 < time }) ?? true else { continue }
            guard writtenText < SyncGitHubIssues.mostText else { return CommentResult(known: known, isComplete: false) }
            known[String(comment.id)] = time
            write(comment, isNew: earlier == nil, on: task, in: &context)
        }
        let present = Set(comments.map { String($0.id) })
        for (key, _) in known where !present.contains(key) {
            known[key] = nil
            guard let id = Int(key).map(GitHubIssueLink.commentID), let old = context.state.comments[id]
            else { continue }
            writtenText += old.text.utf8.count
            context.state.comments[id] = nil
        }
        return CommentResult(known: known, isComplete: true)
    }

    private mutating func write(
        _ comment: GitHubComment, isNew: Bool, on task: Task.ID, in context: inout CommandContext
    ) {
        let id = GitHubIssueLink.commentID(of: comment.id)
        let old = context.state.comments[id]
        guard let text = GitHubIssueReading.text(comment.body), text != old?.text, isNew || old != nil else { return }
        let editedAt = comment.updatedAt > comment.createdAt ? comment.updatedAt : nil
        if var edited = old {
            edited.text = text
            edited.editedAt = editedAt
            context.state.comments[id] = edited
        } else {
            context.state.comments[id] = Comment(
                id: id, taskID: task, text: text, actor: .automatic(rule: .gitHub), createdAt: comment.createdAt,
                editedAt: editedAt, gitHubAuthor: comment.author)
        }
        writtenText += text.utf8.count + (old?.text.utf8.count ?? 0)
        changed.insert(task)
    }

    // MARK: Afterwards

    /// Puts Tasks below the Tasks of their parent issues, also those whose parent arrived only now. A parent the user
    /// chose stays, unless GitHub changed it just now.
    mutating func setParents(in context: inout CommandContext) {
        let waiting = context.state.gitHubIssues.values.filter { $0.parent != nil && !$0.isParentSet }
        guard !waiting.isEmpty else { return }
        let tasks = Dictionary(context.state.gitHubIssues.values.map { ($0.place, $0.taskID) }) { first, _ in first }
        for var link in waiting.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where hasRoom {
            guard let parent = link.parent.flatMap({ tasks[$0.lowercased()] }),
                  context.state.tasks[parent]?.isInTrash == false, var task = context.state.tasks[link.taskID],
                  !task.isInTrash else { continue }
            if task.parentID == nil || reparented.contains(link.id) {
                // A loop with what the user put below it: try again when that is gone.
                guard parent != task.id, !context.state.isSubtask(parent, of: task.id) else { continue }
                if task.parentID != parent {
                    task.parentID = parent
                    context.state.tasks[task.id] = task
                    writtenText += 2 * (task.description?.utf8.count ?? 0)
                }
            }
            link.isParentSet = true
            context.state.gitHubIssues[link.id] = link
            changed.insert(task.id)
        }
    }

    /// Closes what closes together with the closed Tasks, by the settings of their Projects.
    func closeRelatives(in context: inout CommandContext) {
        guard !closed.isEmpty else { return }
        context.closeRelatives(of: closed, keeping: decided)
    }
}

private extension GitHubIssueLink {
    /// Where the issue is, as `parent` of another one names it, in lowercase.
    var place: String { "\(repository)#\(number)".lowercased() }

    /// The issue as it was read, without its Comments.
    init(_ reading: GitHubIssueReading) {
        let issue = reading.issue
        id = Self.id(of: reading.itemID)
        taskID = Self.taskID(of: reading.itemID)
        itemID = reading.itemID
        // The address has the name the repository has now, also when it was renamed since it was connected.
        repository = (GitHubIssuePlace(issue.address)?.repository ?? reading.repository).description
        number = issue.number
        address = issue.address
        title = reading.title
        descriptionDigest = reading.descriptionDigest
        state = Choice(State(issue.state))
        labels = issue.labels.map(\.name).sorted()
        parent = issue.parent?.description
        isParentSet = false
        updatedAt = issue.updatedAt
    }
}

private extension GitHubIssueLink.State {
    init(_ state: GitHubIssue.State) {
        self = switch state {
        case .open: .open
        case .completed: .completed
        case .notPlanned: .notPlanned
        }
    }

    var issueState: GitHubIssue.State {
        switch self {
        case .open: .open
        case .completed: .completed
        case .notPlanned: .notPlanned
        }
    }
}

private extension GitHubIssue.State {
    /// What a Task is closed as; nil while the issue is open.
    var category: StatusCategory? {
        switch self {
        case .open: nil
        case .completed: .completed
        case .notPlanned: .canceled
        }
    }
}

private extension TrackerState {
    /// The Task that follows the issue at `place`, e.g. `dk2la/organaiser#12`.
    func taskID(ofIssue place: String) -> Task.ID? {
        gitHubIssues.values.first { $0.place == place.lowercased() }?.taskID
    }

    /// The label that Tasks of the Project have for one of GitHub's: the one with its name, or the one that was made
    /// for it and renamed since.
    func label(ofGitHub name: String, forTasksIn projectID: Project.ID?) -> TaskLabel? {
        label(named: name, forTasksIn: projectID) ?? label(GitHubIssueLink.labelID(of: name, in: projectID))
    }
}

extension LabelColor {
    /// The color closest to one of GitHub's, given as six hexadecimal digits; gray when it is nearly without color.
    init(gitHub hex: String?) {
        guard let hex, hex.count == 6, let value = Int(hex, radix: 16) else {
            self = .gray
            return
        }
        let parts = [value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF].map { Double($0) / 255 }
        let (red, green, blue) = (parts[0], parts[1], parts[2])
        let high = max(red, green, blue), range = high - min(red, green, blue)
        guard range > 0.1 else {
            self = .gray
            return
        }
        let sixth = if high == red {
            (green - blue) / range
        } else if high == green {
            2 + (blue - red) / range
        } else {
            4 + (red - green) / range
        }
        let hue = sixth < 0 ? 60 * sixth + 360 : 60 * sixth
        let starts: [(Double, LabelColor)] = [
            (345, .red), (285, .pink), (245, .purple), (195, .blue), (165, .teal), (70, .green), (45, .yellow),
            (15, .orange)
        ]
        self = starts.first { hue >= $0.0 }?.1 ?? .red
    }
}
