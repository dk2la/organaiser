import Foundation

/// Moves a Status to another category, as its last Status. Its Tasks stay in it and are completed, canceled
/// or reopened accordingly, and what closes together with them closes too.
public struct SetStatusCategory: Command {
    public static let name = "set_status_category"
    public static let summary = """
        Changes the category of a Status (a board column); it becomes the last Status of the new category. \
        Its Tasks stay in it: they count as completed now when the category becomes completed, as canceled now \
        when it becomes canceled, and as open otherwise. The only Status in a category cannot leave it.
        """
    public static let argumentDescriptions = [
        "statusID": "The id of the Status to change (from list_statuses).",
        "category": "The new Status category."
    ]

    public var statusID: Status.ID
    public var category: StatusCategory

    public init(statusID: Status.ID, category: StatusCategory) {
        self.statusID = statusID
        self.category = category
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Status {
        var status = try context.state.statusToChange(withID: statusID)
        guard status.category != category else { return status }
        _ = try context.state.otherStatus(inCategoryOf: status)
        let siblings = context.state.statuses(in: category, of: status.projectID)
        status.position = (siblings.last?.position ?? -1) + 1
        status.category = category
        let tasks = context.state.tasks.values.filter { $0.statusID == status.id }
        let wereOpen = Set(tasks.map(\.id).filter(context.state.isOpen))
        context.state.statuses[status.id] = status
        for var task in tasks {
            task.enter(status, at: context.now)
            context.state.tasks[task.id] = task
        }
        context.closeRelatives(of: wereOpen, keeping: [])
        return status
    }
}
