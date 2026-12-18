import Foundation
@testable import OrganaiserCore

/// A stand-in for a later editing command (rename, move …): it changes a Task's title and,
/// like every real command, provides nothing for undo or the Activity log itself.
struct RetitleTask: Command {
    static let name = "test_retitle_task"
    var taskID: UUID
    var title: String

    func execute(in context: inout CommandContext) throws(CommandError) {
        guard var task = context.state.tasks[taskID] else { throw .notFound("The Task") }
        task.title = title
        context.state.tasks[taskID] = task
    }
}
