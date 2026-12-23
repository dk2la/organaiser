import OrganaiserCore

/// What a Task card shows, worked out from the domain: the Task key, its earlier keys, the priority
/// mark, the Project, the title and the pills in the prototype's order (Deadline, Planned date,
/// Checklist, Scheduled). Search results put the Status pill first. Plain data, the same on the board,
/// in search results, on Mac and iPhone.
public struct TaskCardContent: Hashable, Sendable {
    public var key: String
    /// "was T-3, WORK-7" when the Task had other keys; nil otherwise. Shown only with `showsStatus`.
    public var earlierKeys: String?
    public var title: String
    public var priority: PriorityMark?
    public var project: PillContent
    public var pills: [PillContent]

    /// - Parameters:
    ///   - status: the Task's Status; a completed or canceled Task is never marked overdue or due soon.
    ///   - project: the Task's Project; nil for an untriaged Task.
    ///   - showsStatus: true in search results, where the Task is not in a Status column.
    public init(task: Task, status: Status?, project: Project?, on days: RelativeDays, showsStatus: Bool = false) {
        let isClosed = status?.category.isClosed ?? false
        key = task.key.description
        title = task.title
        priority = PriorityMark(task.priority)
        self.project = PillContent.project(project)

        var pills: [PillContent] = []
        if showsStatus, let status { pills.append(.status(status)) }
        if let deadline = PillContent.deadline(task.deadline, isClosed: isClosed, on: days) { pills.append(deadline) }
        if let planned = PillContent.planned(task.plannedDate, isClosed: isClosed, on: days) { pills.append(planned) }
        if let progress = task.checklistProgress { pills.append(.checklist(progress)) }
        if !(task.eventLinks ?? []).isEmpty { pills.append(.scheduled) }
        self.pills = pills

        let aliases = task.aliases ?? []
        earlierKeys = showsStatus && !aliases.isEmpty
            ? "was " + aliases.map(\.description).joined(separator: ", ")
            : nil
    }
}
