import Observation
import OrganaiserCore

/// State of one Project's screen: its Tasks, renaming it, changing its Project key and creating Tasks in it.
@MainActor
@Observable
final class ProjectModel {
    private let commands: CommandLayer
    /// The Project's current Project key; follows a key change made here.
    private(set) var projectKey: String

    private(set) var details: ProjectDetails?
    var newName = ""
    var newKey = ""
    var newTaskTitle = ""
    /// The last command error, shown at the top of the screen.
    var errorMessage: String?

    init(commands: CommandLayer, projectKey: String) {
        self.commands = commands
        self.projectKey = projectKey
    }

    func refresh() async {
        do {
            details = try await commands.execute(GetProject(projectKey: projectKey), as: .user)
            if newName.isEmpty { newName = details?.project.name ?? "" }
            if newKey.isEmpty { newKey = projectKey }
        } catch {
            details = nil
            errorMessage = error.localizedDescription
        }
    }

    /// Re-queries whenever the Tracker data changes, including changes synced from another device.
    func followUpdates() async {
        for await _ in await commands.updates() {
            await refresh()
        }
    }

    func rename() async {
        await run(RenameProject(projectKey: projectKey, name: newName))
    }

    /// Gives the Project a new Project key; its Tasks are re-keyed and keep their old keys as aliases.
    func changeKey() async {
        do {
            let change = ChangeProjectKey(projectKey: projectKey, newKey: newKey)
            let project = try await commands.execute(change, as: .user)
            projectKey = project.key
            newKey = project.key
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// Moves the Project with its Tasks and Notes to Trash. Returns whether it succeeded.
    func delete() async -> Bool {
        do {
            _ = try await commands.execute(DeleteProject(projectKey: projectKey), as: .user)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func createTask() async {
        if await run(CreateTask(title: newTaskTitle, projectKey: projectKey)) { newTaskTitle = "" }
    }

    /// Runs `command` as the user, shows its error if it fails, and re-queries. Returns whether it succeeded.
    @discardableResult
    private func run(_ command: some Command) async -> Bool {
        var succeeded = false
        do {
            _ = try await commands.execute(command, as: .user)
            errorMessage = nil
            succeeded = true
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
        return succeeded
    }
}
