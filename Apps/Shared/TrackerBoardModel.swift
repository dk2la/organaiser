import Observation
import OrganaiserCore

/// State of the Tracker board screen. A thin wrapper: every change goes through the command layer.
@MainActor
@Observable
final class TrackerBoardModel {
    private let commands: CommandLayer

    private(set) var board: Board?
    var newTaskTitle = ""
    /// The last command error, shown under the input until the user edits or retries.
    var errorMessage: String?

    init(commands: CommandLayer) {
        self.commands = commands
    }

    func refresh() async {
        do {
            board = try await commands.execute(ListBoard(), as: .user)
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

    /// Moves a Task to another Status (drag and drop or the card's "Move to" menu).
    func move(_ taskID: OrganaiserCore.Task.ID, to statusID: Status.ID) async {
        do {
            _ = try await commands.execute(MoveTask(task: taskID.uuidString, statusID: statusID), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    func createTask() async {
        do {
            _ = try await commands.execute(CreateTask(title: newTaskTitle), as: .user)
            newTaskTitle = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }
}
