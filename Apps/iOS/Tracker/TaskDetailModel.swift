import Foundation
import Observation
import OrganaiserCore

/// State of the Task detail screen. Each changed field is saved with its own command, so every
/// change gets its own Activity log entry and can be undone on its own.
@MainActor
@Observable
final class TaskDetailModel {
    let commands: CommandLayer
    /// The Task's id: stays valid when its Task key changes.
    let taskID: UUID

    private(set) var details: TaskDetails?
    /// The Statuses the Task can have: those of the chosen Project.
    private(set) var statuses: [Status] = []
    /// The Project `statuses` belong to.
    private var statusesProjectID: Project.ID?
    private(set) var projects: [Project] = []
    var title = ""
    var descriptionText = ""
    var priority: Priority?
    var statusID: Status.ID?
    /// The Project the Task is in; nil = untriaged. Changing it re-keys the Task (old keys stay aliases).
    var projectID: Project.ID?
    var hasDeadline = false
    var deadlineDate = Date()
    var hasPlannedDate = false
    var plannedDate = Date()
    var errorMessage: String?
    /// The Events the Task was scheduled in; a deleted one has no `event` (a dead link).
    private(set) var linkedEvents: [LinkedEvent] = []
    /// All calendars, for scheduling and for the Event editor.
    private(set) var calendars: [CalendarInfo] = []
    /// Why the Events cannot be shown or scheduled right now (no calendar access, a calendar error).
    private(set) var calendarMessage: String?
    /// The text of the Checklist item being added.
    var newChecklistItemTitle = ""
    /// The Task key of the Task a Checklist item was last promoted to, to confirm the promotion.
    private(set) var lastPromotedTaskKey: String?

    /// The Task's Checklist items as stored. Checklist changes are saved at once, not with Save.
    var checklist: [ChecklistItem] { details?.task.checklistItems ?? [] }

    init(commands: CommandLayer, taskID: UUID) {
        self.commands = commands
        self.taskID = taskID
    }

    /// Loads the Task and fills the fields from it.
    func load() async {
        do {
            let details = try await commands.execute(GetTask(task: taskID.uuidString), as: .user)
            projects = try await commands.execute(ListProjects(), as: .user)
            statuses = try await listStatuses(of: details.task.projectID)
            statusesProjectID = details.task.projectID
            self.details = details
            title = details.task.title
            descriptionText = details.task.description ?? ""
            priority = details.task.priority
            statusID = details.task.statusID
            projectID = details.task.projectID
            hasDeadline = details.task.deadline != nil
            deadlineDate = details.task.deadline?.start(in: .current) ?? Date()
            hasPlannedDate = details.task.plannedDate != nil
            plannedDate = details.task.plannedDate?.start(in: .current) ?? Date()
        } catch {
            errorMessage = error.localizedDescription
        }
        await loadEvents()
    }

    /// Shows the Statuses of the Project the user chose and the one the Task gets there, unless the user picks
    /// another one. Back in the Task's own Project it is the saved Status again.
    func chosenProjectChanged() async {
        guard let details, projectID != statusesProjectID else { return }
        let projectID = projectID
        do {
            let statuses = try await listStatuses(of: projectID)
            // Else another Project was chosen meanwhile, or this one is already shown.
            guard projectID == self.projectID, projectID != statusesProjectID else { return }
            let chosen = self.statuses.first { $0.id == statusID } ?? details.status
            (self.statuses, statusesProjectID) = (statuses, projectID)
            statusID = projectID == details.task.projectID ? details.status.id : statuses.counterpart(of: chosen)?.id
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func listStatuses(of projectID: Project.ID?) async throws(CommandError) -> [Status] {
        try await commands.execute(ListStatuses(projectKey: projectKey(of: projectID)), as: .user)
    }

    private func projectKey(of projectID: Project.ID?) -> String? {
        projectID.flatMap { id in projects.first { $0.id == id }?.key }
    }

    /// The Capture the Task was created from (on any device), if any.
    private(set) var captureSource: Capture?

    /// Finds the Capture the Task was created from; a storage error is shown, not swallowed.
    func loadCaptureSource() async {
        do {
            let service = AppDependencies.makeCaptureService(commands: commands)
            captureSource = try await service.capture(thatCreated: taskID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Loads the calendars and the Task's scheduled Events.
    /// Removes the Task's link to an Event, e.g. a dead link to an Event deleted in the calendar.
    func removeLink(_ link: EventLink) async {
        do {
            _ = try await commands.execute(RemoveEventLink(task: taskID.uuidString, eventID: link.eventID), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await loadEvents()
    }

    func removePullRequest(_ link: GitHubLink) async {
        _ = await runChecklistCommand(RemoveGitHubLink(link: link.id))
    }

    func loadEvents() async {
        do {
            calendars = try await commands.execute(ListCalendars(), as: .user)
            linkedEvents = try await commands.execute(ListTaskEvents(task: taskID.uuidString), as: .user)
            calendarMessage = nil
        } catch {
            linkedEvents = []
            calendarMessage = error.localizedDescription
        }
    }

    /// Whether there is a calendar the Task can be scheduled in.
    var canSchedule: Bool { !calendars.writableByTitle.isEmpty }

    /// Creates an Event for the Task. Returns the error message, or nil when it was scheduled.
    func schedule(calendarID: String, start: Date, end: Date) async -> String? {
        do {
            let scheduled = try await commands.execute(
                ScheduleTask(task: taskID.uuidString, calendarID: calendarID, start: start, end: end), as: .user
            )
            details?.task.eventLinks = scheduled.task.eventLinks
            await loadEvents()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Saves the fields that differ from the stored Task. Returns true when everything was saved.
    func save() async -> Bool {
        await chosenProjectChanged()  // In case Save came before the chosen Project's Statuses.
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
            // First the Project: the chosen Status is one of its set.
            var currentStatusID = task.statusID
            if projectID != task.projectID {
                currentStatusID = try await commands.execute(
                    MoveTaskToProject(task: reference, projectKey: projectKey(of: projectID)), as: .user).statusID
            }
            if let statusID, statusID != currentStatusID {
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

    /// Moves the Task to Trash. Returns whether it succeeded.
    func delete() async -> Bool {
        do {
            _ = try await commands.execute(DeleteTask(task: taskID.uuidString), as: .user)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// The Task's earlier keys, e.g. "ORG-3, T-1"; nil when it never had another key.
    var aliasesText: String? {
        guard let aliases = details?.task.aliases, !aliases.isEmpty else { return nil }
        return aliases.map(\.description).joined(separator: ", ")
    }

    // MARK: Checklist (each change is its own command, applied immediately)

    func addChecklistItem() async {
        let title = newChecklistItemTitle
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if await runChecklistCommand(AddChecklistItem(task: taskID.uuidString, title: title)) {
            newChecklistItemTitle = ""
        }
    }

    func setDone(_ item: ChecklistItem, _ isDone: Bool) async {
        await runChecklistCommand(SetChecklistItemDone(task: taskID.uuidString, item: item.id, isDone: isDone))
    }

    func rename(_ item: ChecklistItem, to title: String) async {
        guard title != item.title else { return }
        await runChecklistCommand(EditChecklistItem(task: taskID.uuidString, item: item.id, title: title))
    }

    func move(_ item: ChecklistItem, to position: Int) async {
        guard checklist.indices.contains(position), checklist.firstIndex(of: item) != position else { return }
        await runChecklistCommand(MoveChecklistItem(task: taskID.uuidString, item: item.id, position: position))
    }

    /// Applies a drag in the list (`onMove` offsets) as one `move_checklist_item` command.
    func move(fromOffsets source: IndexSet, toOffset destination: Int) async {
        guard let from = source.first else { return }
        let position = destination > from ? destination - 1 : destination
        await move(checklist[from], to: position)
    }

    func remove(_ item: ChecklistItem) async {
        await runChecklistCommand(RemoveChecklistItem(task: taskID.uuidString, item: item.id))
    }

    func promote(_ item: ChecklistItem) async {
        do {
            let promoted = try await commands.execute(
                PromoteChecklistItem(task: taskID.uuidString, item: item.id), as: .user
            )
            lastPromotedTaskKey = promoted.key.description
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await reloadKeepingEdits()
    }

    /// Runs a checklist command and picks up the stored Task. Returns true when it succeeded.
    @discardableResult
    private func runChecklistCommand<C: Command>(_ command: C) async -> Bool {
        var succeeded = false
        do {
            _ = try await commands.execute(command, as: .user)
            errorMessage = nil
            succeeded = true
        } catch {
            errorMessage = error.localizedDescription
        }
        await reloadKeepingEdits()
        return succeeded
    }

    /// Picks up what was stored, keeping the user's unsaved edits to the other fields: after a partial
    /// save a retry only sends what is still different, and checklist changes show at once.
    private func reloadKeepingEdits() async {
        if let details = try? await commands.execute(GetTask(task: taskID.uuidString), as: .user) {
            self.details = details
        }
    }
}
