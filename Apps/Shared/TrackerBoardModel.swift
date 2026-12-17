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
