import Observation
import OrganaiserCore

/// Which Tasks the board shows.
enum BoardFilter: Hashable {
    case allTasks
    /// Tasks without a Project.
    case untriaged
    /// The Tasks of this Project. Kept by id, so the filter stays when the Project key changes.
    case project(id: Project.ID)
}

/// State of the Tracker board screen. A thin wrapper: every change goes through the command layer.
@MainActor
@Observable
final class TrackerBoardModel {
    let commands: CommandLayer

    private(set) var board: ViewResult?
    private(set) var projects: [Project] = []
    var filter: BoardFilter = .allTasks {
        didSet { _Concurrency.Task { await refresh() } }
    }
    var newTaskTitle = ""
    /// The last command error, shown under the input until the user edits or retries.
    var errorMessage: String?

    init(commands: CommandLayer) {
        self.commands = commands
    }

    /// The Project new Tasks go into: the one the board is filtered by, if any.
    var newTaskProjectKey: String? {
        filteredProject?.key
    }

    /// The Project whose Statuses the board shows; nil when it shows all or untriaged Tasks.
    var shownProjectID: Project.ID? { filteredProject?.id }

    /// The Project the board is filtered by, with its current Project key.
    private var filteredProject: Project? {
        guard case .project(let id) = filter else { return nil }
        return projects.first { $0.id == id }
    }

    private var query: ViewQuery {
        switch filter {
        case .allTasks: .board()
        case .untriaged: .board(.project(nil))
        case .project(let id): .board(.project(id.uuidString))
        }
    }

    func refresh() async {
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
            if case .project = filter, filteredProject == nil {
                filter = .allTasks  // The Project is gone (e.g. undone on another device).
                return
            }
            board = try await commands.execute(ListTasks(query), as: .user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-queries whenever the Tracker data changes, including changes synced from another device.
    /// Runs until the calling task is cancelled (the view disappears).
    func followUpdates() async {
        for await _ in await commands.updates() {
            await refresh()
        }
    }

    /// Moves a Task to another Status of its set (the card's "Move to" menu).
    func move(_ taskID: OrganaiserCore.Task.ID, to statusID: Status.ID) async {
        await run(MoveTask(task: taskID.uuidString, statusID: statusID))
    }

    /// Moves a Task into a column (drag and drop). A column of a category stands for the first Status the
    /// Task's own set has there.
    func move(_ taskID: OrganaiserCore.Task.ID, to column: TaskGroup) async {
        guard let board, let category = board.category(of: column) else { return }
        let task = taskID.uuidString
        await run(board.status(of: column).map { MoveTask(task: task, statusID: $0.id) }
            ?? MoveTask(task: task, category: category))
    }

    private func run(_ move: MoveTask) async {
        do {
            _ = try await commands.execute(move, as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// Moves a Task to Trash (the card's "Delete" menu item).
    func delete(_ taskID: OrganaiserCore.Task.ID) async {
        do {
            _ = try await commands.execute(DeleteTask(task: taskID.uuidString), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    func createTask() async {
        do {
            _ = try await commands.execute(CreateTask(title: newTaskTitle, projectKey: newTaskProjectKey), as: .user)
            newTaskTitle = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// The id of the Task with this Task key or alias (any case), for "Go to Key".
    /// Shows a message and returns nil when no Task has it.
    func findTask(key: String) async -> OrganaiserCore.Task.ID? {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        do {
            let details = try await commands.execute(GetTask(task: key), as: .user)
            errorMessage = nil
            return details.task.id
        } catch {
            errorMessage = "No Task has the key “\(key.uppercased())”."
            return nil
        }
    }
}
