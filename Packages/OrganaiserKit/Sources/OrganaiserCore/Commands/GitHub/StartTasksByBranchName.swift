/// Moves Tasks to Started because the user copied their branch names, where the Project asks for that. Only those that
/// are not started yet move.
struct StartTasksByBranchName: Command {
    static let name = "start_tasks_by_branch_name"

    var tasks: [Task.ID]

    /// Returns the Tasks that were started.
    func execute(in context: inout CommandContext) throws(CommandError) -> [Task] {
        var started: [Task] = []
        for id in tasks {
            guard let task = context.state.tasks[id], !task.isInTrash, let project = task.projectID,
                  context.state.projects[project]?.startsWithBranchName == true,
                  let category = context.state.status(of: task)?.category, category < .started else { continue }
            started.append(try context.updateTask(id.uuidString, fields: TaskFields(category: .started)))
        }
        return started
    }
}
