import Foundation

/// The Tasks to choose from when a Task gets a parent or a Relation: with a text those that fit it, otherwise the
/// newest open ones of the same Project. It is not in the catalog: Agents use `SearchTasks`.
struct FindTasksToLink: Query {
    static let name = "find_tasks_to_link"

    /// A Task key or words of the title or description.
    var text: String
    /// The Tasks that are being linked, which cannot be linked to themselves.
    var tasks: [Task.ID]
    /// Tasks to leave out, because the link exists already.
    var excluded: Set<Task.ID> = []

    private static let most = 20

    func execute(in context: inout CommandContext) throws(CommandError) -> [TaskSummary] {
        let found: [Task]
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let projects = Set(tasks.compactMap { context.state.tasks[$0]?.projectID })
            found = context.state.tasks.values
                .filter { task in
                    !task.isInTrash && task.closedAt == nil
                        && (task.projectID.map(projects.contains) ?? projects.isEmpty)
                }
                .sorted { ($0.createdAt, $0.id.uuidString) > ($1.createdAt, $1.id.uuidString) }
        } else {
            found = try SearchTasks(text: text).execute(in: &context).map(\.task)
        }
        let hidden = excluded.union(tasks)
        let state = context.state
        return found.filter { !hidden.contains($0.id) }.prefix(Self.most).compactMap { state.summary(of: $0) }
    }
}
