import Observation
import OrganaiserCore

/// State of the Projects screen: the list of Projects and the form to create one.
@MainActor
@Observable
final class ProjectListModel {
    let commands: CommandLayer

    private(set) var projects: [Project] = []
    var newName = ""
    var newKey = ""
    /// The last command error (e.g. a Project key already in use), shown under the form.
    var errorMessage: String?

    init(commands: CommandLayer) {
        self.commands = commands
    }

    func refresh() async {
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-queries whenever the Tracker data changes, including changes synced from another device.
    func followUpdates() async {
        for await _ in await commands.updates(ignoring: Set(TrackerRecordID.Kind.allCases).subtracting([.project])) {
            await refresh()
        }
    }

    func createProject() async {
        do {
            _ = try await commands.execute(CreateProject(name: newName, key: newKey), as: .user)
            newName = ""
            newKey = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }
}
