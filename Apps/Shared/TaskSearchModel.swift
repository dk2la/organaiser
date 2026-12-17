import Observation
import OrganaiserCore

/// State of the Tracker's Task search. Runs the `SearchTasks` query; the board shows the results
/// instead of its columns while the search text is not blank.
@MainActor
@Observable
final class TaskSearchModel {
    let commands: CommandLayer

    var text = ""
    private(set) var results: [TaskSearchResult] = []
    var errorMessage: String?

    init(commands: CommandLayer) {
        self.commands = commands
    }

    /// Whether there is anything to search for (the board hides its columns then).
    var isSearching: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func search() async {
        guard isSearching else {
            results = []
            errorMessage = nil
            return
        }
        do {
            results = try await commands.execute(SearchTasks(text: text), as: .user)
            errorMessage = nil
        } catch {
            results = []
            errorMessage = error.localizedDescription
        }
    }

    /// Searches again whenever the Tracker data changes, including changes synced from another device.
    func followUpdates() async {
        for await _ in await commands.updates() {
            await search()
        }
    }
}
