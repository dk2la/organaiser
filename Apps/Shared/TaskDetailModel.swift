import Foundation
import Observation
import OrganaiserCore

/// State of the Task detail screen. Each changed field is saved with its own command, so every
/// change gets its own Activity log entry and can be undone on its own.
@MainActor
@Observable
final class TaskDetailModel {
    private let commands: CommandLayer
    /// The Task's id: stays valid when its Task key changes.
    let taskID: UUID

    private(set) var details: TaskDetails?
    private(set) var statuses: [Status] = []
    var title = ""
    var descriptionText = ""
    var priority: Priority?
    var statusID: Status.ID?
    var hasDeadline = false
    var deadlineDate = Date()
    var hasPlannedDate = false
    var plannedDate = Date()
    var errorMessage: String?

    init(commands: CommandLayer, taskID: UUID) {
        self.commands = commands
        self.taskID = taskID
    }

    /// Loads the Task and fills the fields from it.
    func load() async {
        do {
            let details = try await commands.execute(GetTask(task: taskID.uuidString), as: .user)
            statuses = try await commands.execute(ListBoard(), as: .user).columns.map(\.status)
            self.details = details
            title = details.task.title
            descriptionText = details.task.description ?? ""
            priority = details.task.priority
            statusID = details.task.statusID
            hasDeadline = details.task.deadline != nil
            deadlineDate = details.task.deadline?.start(in: .current) ?? Date()
            hasPlannedDate = details.task.plannedDate != nil
            plannedDate = details.task.plannedDate?.start(in: .current) ?? Date()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Saves the fields that differ from the stored Task. Returns true when everything was saved.
    func save() async -> Bool {
        guard let task = details?.task else { return false }
        let reference = taskID.uuidString
        do {
            let newDescription = descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
            let titleChanged = title != task.title
            let descriptionChanged = newDescription != (task.description ?? "")
            if titleChanged || descriptionChanged {
                _ = try await commands.execute(EditTask(
                    task: reference,
                    title: titleChanged ? title : nil,
                    description: descriptionChanged ? newDescription : nil
                ), as: .user)
            }
            if priority != task.priority {
                _ = try await commands.execute(SetTaskPriority(task: reference, priority: priority), as: .user)
            }
            let deadline = hasDeadline ? Day(containing: deadlineDate, in: .current) : nil
            if deadline != task.deadline {
                _ = try await commands.execute(SetTaskDeadline(task: reference, deadline: deadline), as: .user)
            }
            let planned = hasPlannedDate ? Day(containing: plannedDate, in: .current) : nil
            if planned != task.plannedDate {
                _ = try await commands.execute(SetTaskPlannedDate(task: reference, plannedDate: planned), as: .user)
            }
            if let statusID, statusID != task.statusID {
                _ = try await commands.execute(MoveTask(task: reference, statusID: statusID), as: .user)
            }
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            await reloadKeepingEdits()
            return false
        }
    }

    /// After a partial save, picks up what was stored so a retry only sends what is still different.
    private func reloadKeepingEdits() async {
        if let details = try? await commands.execute(GetTask(task: taskID.uuidString), as: .user) {
            self.details = details
        }
    }
}
